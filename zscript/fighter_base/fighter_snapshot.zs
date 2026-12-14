// Everything a fighter's simulation can change, saved before a speculative
// frame so RollbackSession can rewind to it. Snapshots are allocated once when
// the session starts and reused: anything play-scoped created while the engine
// is predicting is destroyed on the next world tic.
//
// A character that adds its own gameplay fields must save them through
// SaveRollbackState / LoadRollbackState, or rollbacks will desync it.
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

	int cancelTics;
	bool inAir;
	Actor lastHitTarget;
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

	// Free slots for character-specific state.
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

		cancelTics = f.cancelTics;
		inAir = f.inAir;
		lastHitTarget = f.lastHitTarget;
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

		f.cancelTics = cancelTics;
		f.inAir = inAir;
		f.lastHitTarget = lastHitTarget;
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
			// ComboSequence is data-scoped, so creating one mid-prediction is safe.
			if (f.combo == null) f.combo = New('ComboSequence');
			CopyCombo(combo, f.combo);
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
	// Override to save character-specific gameplay fields into the snapshot's
	// userInts / userDoubles slots.
	virtual void SaveRollbackState(FighterSnapshot s) {}
	virtual void LoadRollbackState(FighterSnapshot s) {}
}

extend class FighterSnapshot {
	// Name of the first field where the fighter differs from this snapshot,
	// or "" if it matches exactly. Used by the rollback sync test.
	String Mismatch(BaseFighter f) {
		if (f.Pos != position) return "position";
		if (f.Vel != velocity) return "velocity";
		if (f.CurState != actorState) return "state";
		if (f.tics != actorTics) return "tics";
		if (f.Health != health) return "health";
		if (int(f.freezetics) != freezeTics) return "freezetics";
		if (f.Angle != angle) return "angle";
		if (f.Radius != radius || f.Height != height) return "size";
		if (f.bXFLIP != xFlip || f.bSHOOTABLE != shootable) return "flags";
		if (f.cancelTics != cancelTics) return "cancelTics";
		if (f.inAir != inAir) return "inAir";
		if (f.lastHitTarget != lastHitTarget) return "lastHitTarget";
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
		return "";
	}
}
