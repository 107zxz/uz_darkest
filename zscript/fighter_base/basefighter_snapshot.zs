class FighterSnapshot play {
	const USER_SLOTS = 8;

	vector3 position;
	vector3 velocity;
	State actorState;
	int actorTics;
	int health;
	int freezeTics;
	double angle;
	double radius;
	double height;
	bool xFlip;
	bool shootable;
	bool noGravity;   
	
	double superMeter;

	int cancelTics;
	bool inAir;
	int inputQueue[FIGHTER_INPUT_HISTORY];
	int currentInput;
	int btLeft;
	int btRight;

	StateLabel pendingCancelMove;
	State pendingCancelSourceState;
	int pendingCancelSourceTics;
	bool pendingCancelMoveValid;

	bool hasCombo;
	ComboSequence combo;

	// Entries are reused between captures; only the first projectileCount are valid.
	Array<ProjectileState> projectiles;
	int projectileCount;

	int userInts[USER_SLOTS];
	double userDoubles[USER_SLOTS];

	void Capture(BaseFighter f) {
		position = f.Pos;
		velocity = f.Vel;
		actorState = f.CurState;
		actorTics = f.tics;
		health = f.Health;
		freezeTics = f.freezetics;
		angle = f.Angle;
		radius = f.Radius;
		height = f.Height;
		xFlip = f.bXFLIP;
		shootable = f.bSHOOTABLE;
		noGravity = f.bNOGRAVITY;
		
		superMeter = f.superMeter;

		cancelTics = f.cancelTics;
		inAir = f.inAir;
		for (int i = 0; i < FIGHTER_INPUT_HISTORY; i++) inputQueue[i] = f.inputQueue[i];
		currentInput = f.currentInput;
		btLeft = f.bt_left;
		btRight = f.bt_right;

		pendingCancelMove = f.pendingCancelMove;
		pendingCancelSourceState = f.pendingCancelSourceState;
		pendingCancelSourceTics = f.pendingCancelSourceTics;
		pendingCancelMoveValid = f.pendingCancelMoveValid;

		hasCombo = f.combo != null;
		if (hasCombo) {
			if (combo == null) combo = New('ComboSequence');
			CopyCombo(f.combo, combo);
		}
		
		projectileCount = 0;
		for (int i = 0; i < f.ownedProjectiles.Size(); i++) {
			if (!f.ownedProjectiles[i]) continue;
			if (projectileCount == projectiles.Size()) projectiles.Push(New('ProjectileState'));
			projectiles[projectileCount++].Capture(f.ownedProjectiles[i]);
		}

		f.SaveRollbackState(self);
	}

	void Restore(BaseFighter f) {
		f.SetOrigin(position, false);
		f.Vel = velocity;
		if (f.Radius != radius) f.A_SetSize(radius);
		f.Height = height;
		f.SetState(actorState, true);
		f.tics = actorTics;
		f.Health = health;
		f.freezetics = freezeTics;
		f.Angle = angle;
		f.bXFLIP = xFlip;
		f.bSHOOTABLE = shootable;
		f.bNOGRAVITY = noGravity;
		
		f.superMeter = superMeter;

		f.cancelTics = cancelTics;
		f.inAir = inAir;
		for (int i = 0; i < FIGHTER_INPUT_HISTORY; i++) f.inputQueue[i] = inputQueue[i];
		f.currentInput = currentInput;
		f.bt_left = btLeft;
		f.bt_right = btRight;

		f.pendingCancelMove = pendingCancelMove;
		f.pendingCancelSourceState = pendingCancelSourceState;
		f.pendingCancelSourceTics = pendingCancelSourceTics;
		f.pendingCancelMoveValid = pendingCancelMoveValid;


		if (!hasCombo) {
			f.combo = null;
		} else {
			if (f.combo == null) f.combo = New('ComboSequence');
			CopyCombo(combo, f.combo);
		}
		
		// Hide everything current, then bring back what was alive in this snapshot.
		for (int i = 0; i < f.ownedProjectiles.Size(); i++)
			if (f.ownedProjectiles[i]) f.ownedProjectiles[i].Expire();
		f.ownedProjectiles.Clear();
		for (int i = 0; i < projectileCount; i++) {
			if (!projectiles[i].p) continue;
			projectiles[i].Restore();
			f.ownedProjectiles.Push(projectiles[i].p);
		}

		f.LoadRollbackState(self);
	}

	static void CopyCombo(ComboSequence from, ComboSequence to) {
		to.chain = from.chain;
		to.hits = from.hits;
		to.proration = from.proration;
		to.usedMoves.Copy(from.usedMoves);
	}
}

extend class BaseFighter {
	virtual void SaveRollbackState(FighterSnapshot s) {}
	virtual void LoadRollbackState(FighterSnapshot s) {}
}

extend class FighterSnapshot {
	String Mismatch(BaseFighter f) {
		if (f.Pos != position) return "position";
		if (f.Vel != velocity) return "velocity";
		if (f.CurState != actorState) return "state";
		if (f.tics != actorTics) return "tics";
		if (f.Health != health) return "health";
		if (int(f.freezetics) != freezeTics) return "freezetics";
		if (f.Angle != angle) return "angle";
		if (f.Radius != radius || f.Height != height) return "size";
		if (f.bXFLIP != xFlip || f.bSHOOTABLE != shootable || f.bNOGRAVITY != noGravity) return "flags";
		if (f.superMeter != superMeter) return "superMeter";
		if (f.cancelTics != cancelTics) return "cancelTics";
		if (f.inAir != inAir) return "inAir";
		for (int i = 0; i < FIGHTER_INPUT_HISTORY; i++)
			if (f.inputQueue[i] != inputQueue[i]) return "inputQueue";
		if (f.currentInput != currentInput || f.bt_left != btLeft || f.bt_right != btRight) return "input";
		if (f.pendingCancelMoveValid != pendingCancelMoveValid ||
			f.pendingCancelSourceState != pendingCancelSourceState ||
			f.pendingCancelSourceTics != pendingCancelSourceTics) return "pendingCancel";
		if ((f.combo != null) != hasCombo) return "combo";
		if (hasCombo) {
			if (f.combo.chain != combo.chain || f.combo.hits != combo.hits ||
				f.combo.proration != combo.proration ||
				f.combo.usedMoves.Size() != combo.usedMoves.Size()) return "combo";
			for (int m = 0; m < combo.usedMoves.Size(); m++)
				if (f.combo.usedMoves[m] != combo.usedMoves[m]) return "combo";
		}
		if (f.ownedProjectiles.Size() != projectileCount)
			return String.Format("projectile count (%d, expected %d)", f.ownedProjectiles.Size(), projectileCount);
		ProjectileState current = New('ProjectileState');
		for (int i = 0; i < projectileCount; i++) {
			if (!f.ownedProjectiles[i]) return String.Format("projectile %d (destroyed)", i);
			current.Capture(f.ownedProjectiles[i]);
			if (!current.Matches(projectiles[i])) return String.Format("projectile %d", i);
		}
		return "";
	}
}
