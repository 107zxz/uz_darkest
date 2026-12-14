// A fighter's move list: which input starts which state. GroundMoves and
// AirMoves try the bindings in order and the first that matches wins, so the
// order is the input priority (specials before normals, and so on).
//
// The list is built once at spawn by SetupMoves and never changes during a
// match, so rollback snapshots don't need it.

enum EMoveBindingFlags {
	MB_CROUCHING = 1,   // only while holding down; checked before the input
	MB_STANDING = 2,    // only while not holding down; checked before the input
	MB_HELD = 4,        // input is buttons that must all be held right now
	                    // (throws); each is then consumed from the buffer
	MB_DIRECT = 8,      // switch state straight away (CancelIfDifferent)
	                    // instead of queuing a move cancel (CancelToMove)
	MB_HOLD_BACK = 16   // only while back is held right now; checked before
	                    // the input, so letting go keeps the motion buffered
}

class MoveBinding {
	String input;       // motion + button, e.g. "236H"; or buttons for MB_HELD
	StateLabel move;
	int flags;
}

extend class BaseFighter {
	Array<MoveBinding> groundMoveList;
	Array<MoveBinding> airMoveList;

	// The default move list. A character can override this to change its
	// moves: call Super.SetupMoves() and add more, or build its own list.
	virtual void SetupMoves() {
		// Specials
		AddGroundMove("623H", "623H");
		AddGroundMove("214L", "214L");
		AddGroundMove("214M", "214M");
		AddGroundMove("214H", "214H");
		AddGroundMove("236L", "236L");
		AddGroundMove("236M", "236M");
		AddGroundMove("236H", "236H");

		// Throw: special + light held together
		AddGroundMove("LS", "GRAB", MB_HELD);

		// Crouching normals, from a down+button input or while holding down
		AddGroundMove("2L", "N2P");
		AddGroundMove("2M", "N2S");
		AddGroundMove("2H", "N2H");
		AddGroundMove("L", "N2P", MB_CROUCHING);
		AddGroundMove("M", "N2S", MB_CROUCHING);
		AddGroundMove("H", "N2H", MB_CROUCHING);

		// Standing normals
		AddGroundMove("L", "N5P", MB_STANDING);
		AddGroundMove("M", "N5S", MB_STANDING);
		AddGroundMove("H", "N5H", MB_STANDING);

		// Dashes
		AddGroundMove("656", "RUN", MB_DIRECT);
		AddGroundMove("454", "BACKDASH", MB_DIRECT | MB_HOLD_BACK);

		// Air normals
		AddAirMove("L", "J5P");
		AddAirMove("M", "J5S");
		AddAirMove("H", "J5H");
	}

	void BuildMoveList() {
		// PostBeginPlay can run more than once (WorldLoaded calls it again).
		groundMoveList.Clear();
		airMoveList.Clear();
		SetupMoves();
	}

	void AddGroundMove(String input, StateLabel move, int flags = 0) {
		groundMoveList.Push(NewMoveBinding(input, move, flags));
	}

	void AddAirMove(String input, StateLabel move, int flags = 0) {
		airMoveList.Push(NewMoveBinding(input, move, flags));
	}

	static MoveBinding NewMoveBinding(String input, StateLabel move, int flags) {
		MoveBinding b = New('MoveBinding');
		b.input = input;
		b.move = move;
		b.flags = flags;
		return b;
	}

	virtual void GroundMoves() {
		for (int i = 0; i < groundMoveList.Size(); i++)
			if (TryMove(groundMoveList[i])) return;
	}

	virtual void AirMoves() {
		for (int i = 0; i < airMoveList.Size(); i++)
			if (TryMove(airMoveList[i])) return;
	}

	// Start b's move if its input matches. CheckSpecialInput consumes a
	// matched input from the buffer, so conditions that must not consume
	// anything are checked first.
	bool TryMove(MoveBinding b) {
		if ((b.flags & MB_CROUCHING) && !ButtonDown("2")) return false;
		if ((b.flags & MB_STANDING) && ButtonDown("2")) return false;
		if ((b.flags & MB_HOLD_BACK) && !ButtonPressed(bt_left)) return false;

		if (b.flags & MB_HELD) {
			int len = b.input.Length();
			for (int i = 0; i < len; i++)
				if (!InputHasCode(InputCodeAt(b.input, i), inputQueue[0])) return false;
			for (int i = 0; i < len; i++)
				CheckSpecialInput(b.input.Mid(i, 1));
		} else if (!CheckSpecialInput(b.input)) {
			return false;
		}

		if (b.flags & MB_DIRECT) CancelIfDifferent(b.move);
		else CancelToMove(b.move);
		return true;
	}
}
