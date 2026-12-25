const FRAME_DELTA = 0.5833333333;
const SUPER_DEFAULT_FOV = 85.0;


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
	MOVE_WALLBOUNCE = 256,
	MOVE_PROJECTILE = 512
}

extend class BaseFighter {
	int cancelTics;
	ComboSequence combo;
	bool inAir;

	void MovesTick() {
		if (UnlimitedMeter()) superMeter = 1.0;

		if (!otherP.combo && TrainingRegen())
			GiveBody(3);
		
		else if (Health < MatchState.KO_HEALTH) {
			CancelIfDifferent('FALL');
			return;
		} else if (otherP.Health < MatchState.KO_HEALTH) {
			if (InSequence("IDLE") || InSequence("JUMP"))
				CancelIfDifferent('WIN');
			return;
		}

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
			
			freezetics = To60Hz(dmg / 2);
			Vel = (knockback.X * FRAME_DELTA * -Facing(),0,0);
			if (!(flags & MOVE_PROJECTILE))
				inflictor.Vel += (knockback.X * FRAME_DELTA * Facing(),0,0);
			
			if ((ButtonDown("2") && !inAir) || (TrainingBlock() && flags & MOVE_BLOCKLOW))
				SetStateLabel('CROUCHBLOCK');
			else
				SetStateLabel('BLOCK');

			ScreenShake(dmg/4, To60Hz(dmg / 3));
			
			superMeter += dmg * 0.0025;
			superMeter = min(superMeter, 1.0);
			
			return;
		}
		
		
		if (inflictor.combo == null) {
			inflictor.combo = ComboSequence.Init(dmg/7.0*0.1+0.9);
		}
		
		inflictor.combo.AddMoveToCombo(moveName, dmg/7.0*0.1+0.9);
		
		if (!(flags & MOVE_NOSCREENFREEZE))
			freezetics = To60Hz(dmg);
			
		Vel = (knockback.X * FRAME_DELTA * -Facing(),0,knockback.Y * FRAME_DELTA);
		
		// Extra air juggle
		if (inAir)
			Vel += (0, 0, FRAME_DELTA);
		
		TakeHitDamage(inflictor, int(dmg * inflictor.combo.proration));
		if (flags & MOVE_WALLBOUNCE) {
			SetStateLabel('WALLBOUNCE');
		} else
			SetStateLabel('PAIN');

		ScreenShake(dmg/3, To60Hz(dmg / 2));
	}

	void TakeHitDamage(BaseFighter inflictor, int damage) {
		if (damage <= 0) return;

		Health = max(1, Health - damage);

		superMeter += damage * 0.004;
		superMeter = min(superMeter, 1.0);

		int kickback = int(gameinfo.defKickback * G_SkillPropertyFloat(SKILLP_KickbackFactor));
		if (kickback <= 0 || Mass <= 0) return;
		double thrust = clamp((damage * 0.125 * kickback) / Mass, 0., 32.);
		if (thrust < 0.01) return;

		double dir = inflictor.Facing();
		if (Pos.X > inflictor.Pos.X) dir = 1;
		else if (Pos.X < inflictor.Pos.X) dir = -1;
		Vel.X += thrust * dir;
	}

	
	
	void ScreenShake(int intensity, int duration) {
		if (intensity <= 0 || duration <= 0) return;
		if (session) session.TriggerShake(intensity, duration);
		else A_Quake(intensity, duration, 0, 20000, "");
	}
	
	// Whether the opponent is blocking a hit with these MoveFlags right now
	bool OpponentBlocks(int flags) {
		bool blocked = otherP.ButtonPressed(otherP.bt_left);
		
		if (flags & MOVE_BLOCKLOW && !otherP.ButtonPressed(BT_BACK))
			blocked = false;
		if (flags & MOVE_BLOCKHIGH && otherP.ButtonPressed(BT_BACK))
			blocked = false;
			
		blocked |= TrainingBlock();
		
		if (!otherP.CanBlockNow()) blocked = false;
		
		if (flags & MOVE_UNBLOCKABLE) blocked = false;
		
		return blocked;
	}
	
	bool HitLine(double length, Vector2 offset, int dmg, Name pufftype, Vector2 knockback, Name moveName, int flags = 0, Vector2 selfKnockback = (0,0)) {
		
		if (combo && !combo.CanDoMove(moveName))
			return false;
		
		bool blocked = OpponentBlocks(flags);
		
		if (flags & MOVE_GRAB) {
			if (otherP.IsBlocking()) return false;
			
			blocked = false;
		}
		
		if (blocked) pufftype = 'BlockPuff';
		
		FLineTraceData t;
		LineTrace(Angle, length, 0, 0, Height * 0.5 + 8 + offset.y, offset.x, 0, t);
		BaseFighter hitVictim = BaseFighter(t.HitActor);

		if (t.HitType != FLineTraceData.TRACE_HitNone) {
			vector3 effectPos = t.HitLocation - t.HitDir * 10;
			if (hitVictim) {
				SpawnHitEffect(pufftype, effectPos, hitVictim);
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
				
			if (blocked)
				superMeter += dmg * 0.0025;
			else
				superMeter += dmg * 0.005;
			
			superMeter = min(superMeter, 1.0);
		}
		
		return hitVictim != null;
	}

	// HitLine for a projectile that touched the opponent. Unlike HitLine the attacker gets no
	// hitstop, block pushback or cancel window, since they may be far away or doing something else.
	bool ProjectileHit(vector3 hitPos, int dmg, Name pufftype, Vector2 knockback, Name moveName, int flags = 0) {
		// Projectiles outlive a KO, so don't let them change the result of a finished round
		if (Health < MatchState.KO_HEALTH || otherP.Health < MatchState.KO_HEALTH) return false;
		if (combo && !combo.CanDoMove(moveName)) return false;
		if (flags & MOVE_NOHITAIR && otherP.inAir) return false;
		
		bool blocked = OpponentBlocks(flags);
		SpawnHitEffect(blocked ? 'BlockPuff' : pufftype, hitPos, otherP);
		otherP.IAmHit(self, dmg, knockback, blocked, moveName, flags | MOVE_PROJECTILE);
		
		superMeter = min(superMeter + dmg * (blocked ? 0.0025 : 0.005), 1.0);
		return true;
	}

	// First frame of a super move: spends the meter, stops the match and plays an effect over this fighter.
	// The superflash lasts until the move calls EndSuperFlash(), or ends or is interrupted.
	// camOffset moves the camera (forward, up) from its usual spot on this fighter. A lower camFov zooms in more.
	void StartSuper(int freezeFrames, Name effectType, Vector2 camOffset = (0,0), double camFov = SUPER_DEFAULT_FOV) {
		superMeter = 0;
		if (session) {
			session.match.superFreeze = freezeFrames;
			session.match.superFlash = true;
			session.match.superOwner = pIdx;
			session.match.superMove = curstate;
			session.match.superOffset = (bXFLIP ? -camOffset.X : camOffset.X, camOffset.Y);
			session.match.superFov = camFov;
		}
		
		// Undo the forward offset hit effects get, and move towards the camera to draw in front
		SpawnHitEffect(effectType, Pos + (bXFLIP ? 8 : -8, -1, 0), self);
	}

	void EndSuperFlash() {
		if (session && session.match.superOwner == pIdx) session.match.superFlash = false;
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
	
	void SpawnNetworkedProjectile(Name projectileName, vector3 spawnPos) {
		class<Actor> actorClass = projectileName;
		class<NetworkedProjectile> cls = (class<NetworkedProjectile>)(actorClass);
		if (cls == null) return;
		if (session) {
			session.SpawnProjectile(cls, spawnPos, self);
			return;
		}
		NetworkedProjectile proj = NetworkedProjectile(SpawnClientSide(cls, spawnPos));
		if (proj) proj.Launch(self, spawnPos, false);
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
	
	double Facing() {
		return 1 - Angle / 90;
	}

	bool IsGrounded() {
		return Pos.Z == FloorZ;
	}

	bool InSequence(StateLabel label) {
		return InStateSequence(curstate, ResolveState(label));
	}

	
	bool CanBlockNow() {
		return InSequence("IDLE") || InSequence("BLOCK") || InSequence("CROUCHBLOCK") ||
			InSequence("WALK") || InSequence("CROUCH") || InSequence("JUMP");
	}

	bool IsBlocking() {
		return InSequence("BLOCK") || InSequence("CROUCHBLOCK");
	}

	
	static int To60Hz(int tics35) {
		return (tics35 * 60 + 17) / 35;
	}

	void StartJump() {
		Vel.Z = 10 * FRAME_DELTA;
		SetOrigin((Pos.X, Pos.Y, Pos.Z + 1), false);
		SetStateLabel("JUMP");
	}

	
	void JumpFromInput() {
		if (ButtonPressed(BT_MOVELEFT)) Vel.X = -2 * FRAME_DELTA;
		if (ButtonPressed(BT_MOVERIGHT)) Vel.X = 2 * FRAME_DELTA;
		StartJump();
	}

	
	transient CVar trainingBlockVar;
	transient CVar trainingRegenVar;
	transient CVar unlimitedMeterVar;

	bool TrainingBlock() {
		if (multiplayer) return false;
		if (!trainingBlockVar) trainingBlockVar = CVar.FindCVar('sv_trainingblock');
		return trainingBlockVar && trainingBlockVar.GetBool();
	}

	bool TrainingRegen() {
		if (multiplayer) return false;
		if (!trainingRegenVar) trainingRegenVar = CVar.FindCVar('sv_trainingregen');
		return trainingRegenVar && trainingRegenVar.GetBool();
	}

	bool UnlimitedMeter() {
		if (multiplayer) return false;
		if (!unlimitedMeterVar) unlimitedMeterVar = CVar.FindCVar('sv_unlimitedmeter');
		return unlimitedMeterVar && unlimitedMeterVar.GetBool();
	}
}
