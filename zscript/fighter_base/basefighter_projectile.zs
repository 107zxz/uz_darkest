class ProjectileState play {
    State projectileState;
    vector3 position;
    vector3 velocity;
    int projectileTics;
    int freezeTics;
	
	int bornFrame;       
	int ownerIdx;        
	bool pendingReplay;

    NetworkedProjectile p;

    void capture() {
        projectileState = p.curstate;
        position = p.pos;
        velocity = p.vel;
        projectileTics = p.tics;
        freezeTics = p.freezetics;
    }
    
    void restore() {
        p.setState(projectileState, true);
        p.SetOrigin(position, true);
        p.vel = velocity;
        p.tics = projectileTics;
        p.freezetics = freezeTics;
    }
}

class NetworkedProjectile : Actor abstract {

    Default {
        +CLIENTSIDE;
    }

    ProjectileState projectileState;
    bool networked;

    void InitializeProjectile() {
        Tick();
        projectileState = New('ProjectileState');
        projectileState.p = self;
        projectileState.capture();
    }

    void PlaceProjectile(vector3 basePos, BaseFighter source) {
		if (source == null) return;
		bXFLIP = source.bXFLIP;
		int offsetMult = bXFLIP ? -1 : 1;
		double effectZ = basePos.Z;
		SetOrigin((basePos.X + 8 * offsetMult, basePos.Y, effectZ), false);
	}

    override void Tick() {
		if (networked) return;

        Actor.Tick();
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
	}
	
	States {
		SPAWN:
			TNT1 A 0;
		Visible:
			GARL ABCD 3 {SetOrigin(Pos + (1,0,0),true);}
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