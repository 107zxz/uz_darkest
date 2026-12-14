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
	int cancelTics;
	ComboSequence combo;
	bool inAir;
	
// 	int airJumps;

	void MovesTick() {
	
		// DEBUG: Heal outside of combos
		if (!otherP.combo && TrainingRegen())
			GiveBody(3);
		// Death
		else if (Health < MatchState.KO_HEALTH) {
			CancelIfDifferent('FALL');
			return;
		} else if (otherP.Health < MatchState.KO_HEALTH) {
			if (InSequence("IDLE") || InSequence("JUMP"))
				CancelIfDifferent('WIN');
			return;
		}
	
		// This one's important, if we land in an air move early cancel it.
		// Also if you're getting hit and land end the combo
		if (landedThisFrame && inAir) {
			SetStateLabel("LAND");
			inAir = !IsGrounded();
			Vel.Z = 0;
			return;
		}
		inAir = !IsGrounded();

		if (InSequence("IDLE")) HandleIdle();
		if (InSequence("CROUCH")) HandleCrouch();
		if (InSequence("JUMP")) HandleJump();
		if (InSequence("WALK")) HandleWalk();
		if (InSequence("RUN")) HandleRun();
		if (InSequence("BACKDASH")) HandleBackdash();
			
		// Cancels
		if (cancelTics > 0) {
			cancelTics -= 1;
			
			if (!inAir) {
				if (ButtonDown("8") || CheckSpecialInput("8")) {
					JumpFromInput();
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
			freezetics = To60Hz(dmg / 2);
			Vel = (knockback.X * FRAME_DELTA * -Facing(),0,0);
			inflictor.Vel += (knockback.X * FRAME_DELTA * Facing(),0,0);
			
			if ((ButtonDown("2") && !inAir) || (TrainingBlock() && flags & MOVE_BLOCKLOW))
				SetStateLabel('CROUCHBLOCK');
			else
				SetStateLabel('BLOCK');

			ScreenShake(dmg/4, To60Hz(dmg / 3));
			return;
		}
		
		// Combo stuff
		if (inflictor.combo == null) {
			inflictor.combo = ComboSequence.Init(dmg/7.0*0.1+0.9);
		}
		
		inflictor.combo.AddMoveToCombo(moveName, dmg/7.0*0.1+0.9);
		
		if (!(flags & MOVE_NOSCREENFREEZE))
			freezetics = To60Hz(dmg);
		Vel = (knockback.X * FRAME_DELTA * -Facing(),0,knockback.Y * FRAME_DELTA);
		
		// Juggle bonus
		if (inAir)
			Vel += (0, 0, FRAME_DELTA);
		
		TakeHitDamage(inflictor, int(dmg * inflictor.combo.proration));
		if (flags & MOVE_WALLBOUNCE) {
			SetStateLabel('WALLBOUNCE');
		} else
			SetStateLabel('PAIN');

		ScreenShake(dmg/3, To60Hz(dmg / 2));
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
		double dir = inflictor.Facing();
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
			
		blocked |= TrainingBlock();
		
		if (!otherP.CanBlockNow()) blocked = false;
		
		if (flags & MOVE_UNBLOCKABLE) blocked = false;
		
		if (flags & MOVE_GRAB) {
			if (otherP.IsBlocking()) return false;
			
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
			if (hitVictim) {
				SpawnHitEffect(pufftype, effectPos, hitVictim);
				victimEffectThisFrame = true;
			} else {
				QueueWhiffEffect(pufftype, effectPos);
			}
		}

		if (hitVictim) {
			if (flags & MOVE_NOHITAIR && hitVictim.inAir) {
				return false;
			}
		
			hitVictim.IAmHit(self, dmg, knockback, blocked, moveName, flags);
			
			
			if (!(flags & MOVE_NOSCREENFREEZE))
				freezetics = To60Hz(dmg);
			Vel += (selfKnockback.X * FRAME_DELTA * Facing(),0,selfKnockback.Y * FRAME_DELTA);
			
			if (!(flags & MOVE_NOCANCEL))
				cancelTics = To60Hz(dmg + 8);
		}
		
		return hitVictim != null;
	}

	// Moves probe with several HitLines in a row (HitLine(a) || HitLine(b)).
	// A probe that only hits a wall or plane would spark on every probe, and
	// next to the spark on the opponent if a later probe connects. Keep the
	// first such spark of the frame and only show it if nothing was hit.
	// Cosmetic and flushed within the frame, so snapshots never need it.
	bool whiffPending;
	Name whiffEffectType;
	vector3 whiffEffectPos;
	bool victimEffectThisFrame;

	void QueueWhiffEffect(Name effectType, vector3 effectPos) {
		if (whiffPending) return;
		whiffPending = true;
		whiffEffectType = effectType;
		whiffEffectPos = effectPos;
	}

	// Called once per frame after both fighters' state steps.
	void FlushWhiffEffect() {
		if (whiffPending && !victimEffectThisFrame)
			SpawnHitEffect(whiffEffectType, whiffEffectPos, null);
		whiffPending = false;
		victimEffectThisFrame = false;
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
		if (!InSequence(newState))
			SetStateLabel(newState);
	}

	void CancelToMove(StateLabel move) {
		if (pendingCancelMoveValid || InSequence(move))
			return;

		pendingCancelMove = move;
		pendingCancelSourceState = curstate;
		pendingCancelSourceTics = tics;
		pendingCancelMoveValid = true;
	}
	
	virtual void HandleIdle() {
	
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
		
		if (ButtonPressed(BT_FORWARD) && IsGrounded()) JumpFromInput();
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
		
		if (ButtonPressed(BT_FORWARD) && IsGrounded()) JumpFromInput();
	}
	
	void HandleRun() {
		cancelTics = 0;
		if (ButtonPressed(bt_right)) {
			SetOrigin((Pos.X + 5 * FRAME_DELTA * Facing(), Pos.Y, Pos.Z), true);
			
			if (ButtonDown("9")) {
				Vel.X = 5 * FRAME_DELTA * Facing();
				StartJump();
				return;
			}
			
			GroundMoves();
		} else {
			SetStateLabel("IDLE");
		}
	}

	
	void HandleBackdash() {
		cancelTics = 0;
		SetOrigin((Pos.X - 7 * FRAME_DELTA * Facing(), Pos.Y, Pos.Z), true);
	}
	
	virtual void HandleCrouch() {
		if (!ButtonPressed(BT_BACK)) {
			SetStateLabel("IDLE");
		}
		
		GroundMoves();
	}
	
	virtual void HandleJump() {
		if (IsGrounded()) {
			Vel.X = 0;
			SetStateLabel("IDLE");
			GroundMoves();
		} else {
			AirMoves();
		}
	}
	

	// ---- Helpers -----------------------------------------------------------

	// +1 facing right (Angle 0), -1 facing left (Angle 180).
	double Facing() {
		return 1 - Angle / 90;
	}

	bool IsGrounded() {
		return Pos.Z == FloorZ;
	}

	bool InSequence(StateLabel label) {
		return InStateSequence(curstate, ResolveState(label));
	}

	// States in which this fighter can block an incoming hit.
	bool CanBlockNow() {
		return InSequence("IDLE") || InSequence("BLOCK") || InSequence("CROUCHBLOCK") ||
			InSequence("WALK") || InSequence("CROUCH") || InSequence("JUMP");
	}

	bool IsBlocking() {
		return InSequence("BLOCK") || InSequence("CROUCHBLOCK");
	}

	// Durations were tuned in 35 Hz tics; the game runs at 60.
	static int To60Hz(int tics35) {
		return (tics35 * 60 + 17) / 35;
	}

	void StartJump() {
		Vel.Z = 10 * FRAME_DELTA;
		SetOrigin((Pos.X, Pos.Y, Pos.Z + 1), false);
		SetStateLabel("JUMP");
	}

	// Neutral or diagonal jump from the held direction.
	void JumpFromInput() {
		if (ButtonPressed(BT_MOVELEFT)) Vel.X = -2 * FRAME_DELTA;
		if (ButtonPressed(BT_MOVERIGHT)) Vel.X = 2 * FRAME_DELTA;
		StartJump();
	}

	// Training options. Server cvars, so the same on every peer.
	transient CVar trainingBlockVar;
	transient CVar trainingRegenVar;

	bool TrainingBlock() {
		if (!trainingBlockVar) trainingBlockVar = CVar.FindCVar('sv_trainingblock');
		return trainingBlockVar && trainingBlockVar.GetBool();
	}

	bool TrainingRegen() {
		if (!trainingRegenVar) trainingRegenVar = CVar.FindCVar('sv_trainingregen');
		return trainingRegenVar && trainingRegenVar.GetBool();
	}
}
