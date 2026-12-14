const FRAME_DELTA = 0.5833333333;

// These are damage values, not tic durations; keep gameplay damage unchanged.
const HITSTUN_LIGHT = 3;
const HITSTUN_MEDIUM = 5;
const HITSTUN_HEAVY = 6;


enum MoveFlags {
	MOVE_BLOCKLOW = 1,
	MOVE_BLOCKHIGH = 2,
	MOVE_UNBLOCKABLE = 4,
	MOVE_NOHITAIR = 8,
	MOVE_NOHITGROUND = 16,
	MOVE_NOCANCEL = 32,
	MOVE_GRAB = 64,
	MOVE_NOSCREENFREEZE = 128,
	MOVE_WALLBOUNCE = 256
}

extend class BaseFighter {
	Actor lastHitTarget;
	int cancelTics;
	ComboSequence combo;
	bool inAir;
	
// 	int airJumps;

	void MovesPostBeginPlay() {
	
	}
	
	void MovesTick() {
	
		// DEBUG: Heal outside of combos
		if (!otherP.combo && Cvar.FindCVar("sv_trainingregen").GetBool())
			GiveBody(3);
		// Death
		else if (Health < 18) {
			CancelIfDifferent('FALL');
			return;
		} else if (otherP.Health < 18) {
			if (InStateSequence(curstate, ResolveState("IDLE")) || InStateSequence(curstate, ResolveState("JUMP")))
				CancelIfDifferent('WIN');
			return;
		}
	
		// This one's important, if we land in an air move early cancel it.
		// Also if you're getting hit and land end the combo
		if (landedThisFrame && inAir) {
// 			Console.Printf("Hiii");
			SetStateLabel("LAND");
			inAir = Pos.Z != FloorZ;
			Vel.Z = 0;
			return;
		}
		inAir = Pos.Z != FloorZ;

		if (InStateSequence(curstate, ResolveState("IDLE"))) HandleIdle();
		if (InStateSequence(curstate, ResolveState("CROUCH"))) HandleCrouch();
		if (InStateSequence(curstate, ResolveState("JUMP"))) HandleJump();
		if (InStateSequence(curstate, ResolveState("WALK"))) HandleWalk();
		if (InStateSequence(curstate, ResolveState("RUN"))) HandleRun();
// 		if (InStateSequence(curstate, ResolveState("RUNSTOP"))) HandleRunStop();
		if (InStateSequence(curstate, ResolveState("BACKDASH"))) HandleBackdash();
			
		// Cancels
		if (cancelTics > 0) {
			cancelTics -= 1;
			
			if (!inAir) {
				if (ButtonDown("8") || CheckSpecialInput("8")) {
					if (ButtonPressed(BT_MOVELEFT)) Vel.X = -2 * FRAME_DELTA;
					if (ButtonPressed(BT_MOVERIGHT)) Vel.X = 2 * FRAME_DELTA;
					Vel.Z = 10 * FRAME_DELTA;
					SetOrigin((Pos.X,Pos.Y,Pos.Z+1),false);
					SetStateLabel("JUMP");
					AirMoves();
				} else GroundMoves();
			} else {
				AirMoves();
			}
		}
	}
	
	void IAmHit(BaseFighter inflictor, int dmg, Vector2 knockback, bool blocked, Name moveName, int flags) {
		if (blocked) {
			// if (!(flags & MOVE_NOSCREENFREEZE))
			freezetics = ((dmg / 2) * 60 + 17) / 35;
			Vel = (knockback.X * FRAME_DELTA * -(1-Angle / 90),0,0);
			inflictor.Vel += (knockback.X * FRAME_DELTA * (1-Angle / 90),0,0);
			
			if ((ButtonDown("2") && !inAir) || (CVar.FindCVar("sv_trainingblock").GetBool() && flags & MOVE_BLOCKLOW))
				SetStateLabel('CROUCHBLOCK');
			else
				SetStateLabel('BLOCK');

			ScreenShake(dmg/4, ((dmg / 3) * 60 + 17) / 35);
			return;
		}
		
		// Combo stuff
		if (inflictor.combo == null) {
			inflictor.combo = ComboSequence.Init(dmg/7.0*0.1+0.9);
		}
		
		inflictor.combo.AddMoveToCombo(moveName, dmg/7.0*0.1+0.9);
		
		if (!(flags & MOVE_NOSCREENFREEZE))
			freezetics = (dmg * 60 + 17) / 35;
		Vel = (knockback.X * FRAME_DELTA * -(1-Angle / 90),0,knockback.Y * FRAME_DELTA);
		
		// Juggle bonus
		if (inAir)
			Vel += (0, 0, FRAME_DELTA);
		
		TakeHitDamage(inflictor, int(dmg * inflictor.combo.proration));
		if (flags & MOVE_WALLBOUNCE) {
			SetStateLabel('WALLBOUNCE');
		} else
			SetStateLabel('PAIN');

		ScreenShake(dmg/3, ((dmg / 2) * 60 + 17) / 35);
	}

	// Health and knockback from a hit, applied directly instead of through
	// DamageMobj. DamageMobj rolls the engine RNG for pain chance and fires
	// engine side effects, neither of which a rollback can rewind. The result
	// matches what DamageMobj did for a fighter: BUDDHA keeps health at 1 or
	// more, and ApplyKickback pushes the victim away from the attacker. (The
	// pain state it entered is replaced by PAIN/WALLBOUNCE straight after.)
	void TakeHitDamage(BaseFighter inflictor, int damage) {
		if (damage <= 0) return;
		Health = max(1, Health - damage);

		int kickback = int(gameinfo.defKickback * G_SkillPropertyFloat(SKILLP_KickbackFactor));
		if (kickback <= 0 || Mass <= 0) return;
		double thrust = clamp((damage * 0.125 * kickback) / Mass, 0., 32.);
		if (thrust < 0.01) return;

		// The engine pushes along the attacker-to-victim angle. Fighters share
		// one line, so that is just a sign. (If they overlap exactly it picks a
		// random angle; use the attacker's facing so the result is deterministic.)
		double dir = 1 - inflictor.Angle / 90;
		if (Pos.X > inflictor.Pos.X) dir = 1;
		else if (Pos.X < inflictor.Pos.X) dir = -1;
		Vel.X += thrust * dir;
	}

	// Cosmetic shake. With a session it is part of the rewindable simulation;
	// otherwise this is the plain engine quake it replaced.
	void ScreenShake(int intensity, int duration) {
		if (intensity <= 0 || duration <= 0) return;
		if (session) session.TriggerShake(intensity, duration);
		else A_Quake(intensity, duration, 0, 20000, "");
	}
	
	bool HitLine(double length, Vector2 offset, int dmg, Name pufftype, Vector2 knockback, Name moveName, int flags = 0, Vector2 selfKnockback = (0,0)) {
		// Whiff if we're outta usages
		if (combo && !combo.CanDoMove(moveName))
			return false;
		
		bool blocked;
		blocked = otherP.ButtonPressed(otherP.bt_left);
		
		// High/Low
		if (flags & MOVE_BLOCKLOW && !otherP.ButtonPressed(BT_BACK))
			blocked = false;
		if (flags & MOVE_BLOCKHIGH && otherP.ButtonPressed(BT_BACK))
			blocked = false;
			
		blocked |= CVar.FindCVar("sv_trainingblock").GetBool();
		
		if (!otherP.curState.InStateSequence(otherP.ResolveState('IDLE')) &&
			!otherP.curState.InStateSequence(otherP.ResolveState('BLOCK')) &&
			!otherP.curState.InStateSequence(otherP.ResolveState('CROUCHBLOCK')) &&
			!otherP.curState.InStateSequence(otherP.ResolveState('WALK')) &&
			!otherP.curState.InStateSequence(otherP.ResolveState('CROUCH')) &&
			!otherP.curState.InStateSequence(otherP.ResolveState('JUMP'))
		) {
			blocked = false; 
		}
		
		if (flags & MOVE_UNBLOCKABLE) blocked = false;
		
		if (flags & MOVE_GRAB) {
			if (otherP.curState.InStateSequence(otherP.ResolveState('BLOCK')) ||
			otherP.curState.InStateSequence(otherP.ResolveState('CROUCHBLOCK'))) {
				return false;
			}
			
			blocked = false;
		}
		
		if (blocked) pufftype = 'BlockPuff';

		// LineTrace is the side-effect-free form of the old zero-damage
		// LineAttack: it spawns nothing and never touches the RNG, so a frame
		// can be re-run safely. LineAttack started its trace at
		// Height/2 + 8 above the feet; LineTrace starts at the feet.
		FLineTraceData t;
		LineTrace(Angle, length, 0, 0, Height * 0.5 + 8 + offset.y, offset.x, 0, t);
		BaseFighter hitVictim = BaseFighter(t.HitActor);

		if (t.HitType != FLineTraceData.TRACE_HitNone && t.HitType != FLineTraceData.TRACE_HasHitSky) {
			// Where LineAttack placed its puff: backed off the hit point by 10
			// for an actor, 4 for a wall or plane.
			vector3 effectPos = t.HitLocation - t.HitDir * (hitVictim ? 10 : 4);
			SpawnHitEffect(pufftype, effectPos, hitVictim);
		}

		if (hitVictim) {
			if (flags & MOVE_NOHITAIR && hitVictim.inAir) {
				return false;
			}
		
			hitVictim.IAmHit(self, dmg, knockback, blocked, moveName, flags);
			
			
			if (!(flags & MOVE_NOSCREENFREEZE))
				freezetics = (dmg * 60 + 17) / 35;
			Vel += (selfKnockback.X * FRAME_DELTA * (1-Angle / 90),0,selfKnockback.Y * FRAME_DELTA);
			
			if (!(flags & MOVE_NOCANCEL))
				cancelTics = ((dmg + 8) * 60 + 17) / 35;
		}
		
		return hitVictim != null;
	}

	void SpawnHitEffect(Name effectType, vector3 effectPos, BaseFighter victim) {
		class<Actor> actorClass = effectType;
		class<FighterHitEffect> cls = (class<FighterHitEffect>)(actorClass);
		if (cls == null) return;
		if (session) {
			session.SpawnHitEffect(cls, effectPos, self, victim);
			return;
		}
		FighterHitEffect effect = FighterHitEffect(SpawnClientSide(cls, effectPos));
		if (effect) effect.InitializeHitEffect(self, victim);
	}
	
	void CancelIfDifferent(StateLabel newState) {
		if (!curState.InStateSequence(ResolveState(newState)))
			SetStateLabel(newState);
	}

	void CancelToMove(StateLabel move) {
		if (pendingCancelMoveValid || curState.InStateSequence(ResolveState(move)))
			return;

		pendingCancelMove = move;
		pendingCancelSourceState = curstate;
		pendingCancelSourceTics = tics;
		pendingCancelMoveValid = true;
	}
	
	virtual void HandleIdle() {
	
		// TRAINING MODE EXCLUSIVE. Regen hp
		
		
		// End combo
		if (otherP.combo)
			otherP.combo = null;
	
		if (otherP && Pos.X < otherP.Pos.X) {
			Angle = 0;
			bXFLIP = false;
		} 
		if (otherP && Pos.X > otherP.Pos.X) {
			Angle = 180;
			bXFLIP = true;
		}
	

		if (ButtonPressed(BT_MOVELEFT)) {
			SetStateLabel("WALK");
		}
		if (ButtonPressed(BT_MOVERIGHT)) {
			SetStateLabel("WALK");
		}
		
		if (ButtonDown("2")) SetStateLabel("CROUCH");
		
		GroundMoves();
		
		if ((ButtonPressed(BT_FORWARD)) && (Pos.Z == FloorZ)) {
		
			if (ButtonPressed(BT_MOVELEFT)) Vel.X = -2 * FRAME_DELTA;
			if (ButtonPressed(BT_MOVERIGHT)) Vel.X = 2 * FRAME_DELTA;
			Vel.Z = 10 * FRAME_DELTA;
			SetOrigin((Pos.X,Pos.Y,Pos.Z+1),false);
			SetStateLabel("JUMP");
		}
	}
	
	void HandleWalk() {
		if (!ButtonPressed(BT_MOVELEFT) && !ButtonPressed(BT_MOVERIGHT))
			SetStateLabel("IDLE");
		
		if (ButtonPressed(BT_MOVELEFT)) {
			SetOrigin((Pos.X - 2 * FRAME_DELTA, Pos.Y, Pos.Z), true);
		}
		if (ButtonPressed(BT_MOVERIGHT)) {
			SetOrigin((Pos.X + 2 * FRAME_DELTA, Pos.Y, Pos.Z), true);
		}
		
		if (ButtonPressed(BT_BACK)) SetStateLabel("CROUCH");
		
		GroundMoves();
		
		if ((ButtonPressed(BT_FORWARD)) && Pos.Z == FloorZ) {
			if (ButtonPressed(BT_MOVELEFT)) Vel.X = -2 * FRAME_DELTA;
			if (ButtonPressed(BT_MOVERIGHT)) Vel.X = 2 * FRAME_DELTA;
			Vel.Z = 10 * FRAME_DELTA;
			SetOrigin((Pos.X,Pos.Y,Pos.Z+1),false);
			SetStateLabel("JUMP");
		}
	}
	
	void HandleRun() {
		cancelTics = 0;
		if (ButtonPressed(bt_right)) {
			SetOrigin((Pos.X + 5 * FRAME_DELTA * (1-Angle / 90), Pos.Y, Pos.Z), true);
			
			if (ButtonDown("9")) {
				Vel.Z = 10 * FRAME_DELTA;
				Vel.X = 5 * FRAME_DELTA * (1-Angle / 90);
				SetOrigin((Pos.X,Pos.Y,Pos.Z+1),false);
				SetStateLabel("JUMP");
				return;
			}
			
			GroundMoves();
		} else {
			SetStateLabel("IDLE");
		}
	}

	
	void HandleBackdash() {
		cancelTics = 0;
		SetOrigin((Pos.X - 7 * FRAME_DELTA * (1-Angle / 90), Pos.Y, Pos.Z), true);
	}
	
	virtual void HandleCrouch() {
		if (!ButtonPressed(BT_BACK)) {
			SetStateLabel("IDLE");
		}
		
		GroundMoves();
	}
	
	virtual void HandleJump() {
		
	
		if (Pos.Z == FloorZ) {
			Vel.X = 0;
			SetStateLabel("IDLE");
			GroundMoves();
		} else
		
		AirMoves();
	}
	
	virtual void GroundMoves() {
	
		if (CheckSpecialInput("623H")) {
			CancelToMove("623H");
			return;
 		}
// 		if (CheckSpecialInput("626H")) {
// 			CancelIfDifferent("623H");
// 			return;
//  		}
		if (CheckSpecialInput("214L")) {
			CancelToMove("214L");
			return;
 		}
		if (CheckSpecialInput("214M")) {
			CancelToMove("214M");
			return;
 		}
		if (CheckSpecialInput("214H")) {
			CancelToMove("214H");
			return;
 		}
		if (CheckSpecialInput("236L")) {
			CancelToMove("236L");
			return;
 		}
		if (CheckSpecialInput("236M")) {
			CancelToMove("236M");
			return;
 		}
		if (CheckSpecialInput("236H")) {
			CancelToMove("236H");
			return;
 		}
		
		// Regular throw
		if ((ButtonDown("S") && ButtonDown("L"))) {
			CheckSpecialInput("L");
			CheckSpecialInput("S");
// 			Console.Printf("Throw attempt");
			CancelToMove("GRAB");
			return;
		}

		if (CheckSpecialInput("2L")) {CancelToMove("N2P"); return;}
		if (CheckSpecialInput("2M")) {CancelToMove("N2S"); return;}
		if (CheckSpecialInput("2H")) {CancelToMove("N2H"); return;}
		
		if (ButtonDown("2")) {
			if (CheckSpecialInput("L")) {CancelToMove("N2P"); return;}
			if (CheckSpecialInput("M")) {CancelToMove("N2S"); return;}
			if (CheckSpecialInput("H")) {CancelToMove("N2H"); return;}
		} else {
			if (CheckSpecialInput("L")) {CancelToMove("N5P"); return;}
			if (CheckSpecialInput("M")) {CancelToMove("N5S"); return;}
			if (CheckSpecialInput("H")) {CancelToMove("N5H"); return;}
		}
		
		// Dash
		if (CheckSpecialInput("656")) {CancelIfDifferent("RUN"); return;}
		if (CheckSpecialInput("454") && ButtonPressed(bt_left)) {CancelIfDifferent("BACKDASH"); return;}
		
		
	}
	
	virtual void AirMoves() {
		if (CheckSpecialInput("L")) {CancelToMove("J5P"); return;}
		if (CheckSpecialInput("M")) {CancelToMove("J5S"); return;}
		if (CheckSpecialInput("H")) {CancelToMove("J5H"); return;}
	}
}