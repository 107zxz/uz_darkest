// Value copy of one projectile, stored in FighterSnapshot.
// Must not be "play" scoped: snapshots are captured while the engine is predicting,
// and it destroys any play object created during prediction.
class ProjectileState {
	NetworkedProjectile p;

	State actorState;
	int actorTics;
	vector3 position;
	vector3 velocity;
	double angle;
	bool xFlip;
	bool invisible;

	void Capture(NetworkedProjectile proj) {
		p = proj;
		actorState = p.curstate;
		actorTics = p.tics;
		position = p.Pos;
		velocity = p.Vel;
		angle = p.Angle;
		xFlip = p.bXFLIP;
		invisible = p.bINVISIBLE;
	}

	play void Restore() {
		p.SetState(actorState, true);
		p.tics = actorTics;
		p.SetOrigin(position, true);
		p.Vel = velocity;
		p.Angle = angle;
		p.bXFLIP = xFlip;
		p.bINVISIBLE = invisible;
		p.expired = false;
	}

	bool Matches(ProjectileState o) const {
		return actorState == o.actorState && actorTics == o.actorTics &&
			position == o.position && velocity == o.velocity &&
			angle == o.angle && xFlip == o.xFlip && invisible == o.invisible;
	}
}

// In a session the owning fighter steps this actor, not the engine.
// To remove one from a state action call Expire(), not Destroy(): a rollback may need it back.
class NetworkedProjectile : Actor abstract {
	// Furthest X the camera can show: it pans to +-80 and sees about 233 either side on a
	// 32:9 screen. Fixed, not read from the camera, so every client expires at the same frame.
	const OFFSCREEN_X = 320;

	BaseFighter source;
	bool networked;
	int bornFrame;
	int endFrame;
	bool expired;
	bool pendingReplay;

	Default {
		+CLIENTSIDE;
	}

	// Used for new projectiles and for ones reused by a replay, so both start identically.
	void Launch(BaseFighter owner, vector3 basePos, bool reused) {
		source = owner;
		expired = false;
		pendingReplay = false;
		bXFLIP = source.bXFLIP;
		bINVISIBLE = Default.bINVISIBLE;
		Angle = source.Angle;
		Vel = (0, 0, 0);
		SetOrigin((basePos.X, basePos.Y, basePos.Z), reused);
		SetStateLabel('Spawn');
	}

	// Called every frame this overlaps the opponent. Usually calls source.ProjectileHit().
	// Return true to use up the projectile.
	virtual bool OnContact() { return false; }

	bool TouchingOpponent() {
		if (!source || !source.otherP) return false;
		BaseFighter victim = source.otherP;
		return victim.bSHOOTABLE &&
			Abs(Pos.X - victim.Pos.X) < Radius + victim.Radius &&
			Pos.Z < victim.Pos.Z + victim.Height && Pos.Z + Height > victim.Pos.Z;
	}

	void AfterStep() {
		if (bDESTROYED || expired) return;
		if (TouchingOpponent() && OnContact()) Expire();
		else if (Abs(Pos.X) > OFFSCREEN_X + Radius * 2) Expire();
	}

	void SimStep() {
		StepState();
		AfterStep();
	}

	void StepState() {
		if (tics == -1) return;
		if (--tics > 0) return;
		if (curstate.NextState) SetState(curstate.NextState);
		else Expire();
	}

	void Expire() {
		if (!networked) {
			Destroy();
			return;
		}
		expired = true;
		bINVISIBLE = true;
		if (source && source.session) endFrame = source.session.currentFrame;
	}

	override void Tick() {
		if (networked) return;
		Super.Tick();
		AfterStep();
	}
}

// class NetworkedProjectile : Actor {
	

// 	Default {
// 		+CLIENTSIDE;
// 	}

// 	virtual double HitEffectVerticalOffset() { return -32; }

// 	void PlaceProjectile(vector3 basePos, BaseFighter source) {
// 		if (source == null) return;
// 		bXFLIP = source.bXFLIP;
// 		int offsetMult = bXFLIP ? -1 : 1;
// 		double effectZ = basePos.Z + HitEffectVerticalOffset();
// 		SetOrigin((basePos.X + 8 * offsetMult, basePos.Y, effectZ), false);
// 	}

// 	void InitializeProjectile(BaseFighter source) {
// 		PlaceProjectile(Pos, source);
// 		SetStateLabel('Visible');
// 	}
// }

class ProjectileTest : NetworkedProjectile {
	Default {
		+NOGRAVITY;
		Scale 0.3;
		Radius 7;
		Height 14;
	}

	override bool OnContact() {
		return source.ProjectileHit(Pos, HITSTUN_MEDIUM, 'SmashPuff', (1.61,0), '236L');
	}
	
	States {
		SPAWN:
			TNT1 A 0;
		Visible:
			GARL AAABBBCCCDDD 1 {SetOrigin(Pos + 4*(bXFLIP ? -1 : 1,0,0),true);}
			// GARL ABCD 3 {Vel.X = 3;}
			Loop;
	}
}

// class ProjectileTest : NetworkedProjectile {
// 	override double HitEffectVerticalOffset() { return 0; }
	
// 	Default {
// 		+NOGRAVITY;
// 		Scale 0.3;
// 	}
	
// 	States {
// 		SPAWN:
// 			TNT1 A 0;
// 		Visible:
// 			GARL ABCD 3 {SetOrigin(Pos + (3,0,0),true);}
// 			Loop;
// 	}
// }