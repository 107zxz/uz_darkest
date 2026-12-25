enum EMoveBindingFlags {
	MB_CROUCHING = 1,   
	MB_STANDING = 2,    
	MB_HELD = 4,        
	                    
	MB_DIRECT = 8,      
	                    
	MB_HOLD_BACK = 16,
	MB_SUPER = 32       // needs a full super meter
}

class MoveBinding {
	String input;       
	StateLabel move;
	int flags;
}

extend class BaseFighter {
	Array<MoveBinding> groundMoveList;
	Array<MoveBinding> airMoveList;

	virtual void SetupMoves() {
		
		AddGroundMove("623H", "623H");
		AddGroundMove("214L", "214L");
		AddGroundMove("214M", "214M");
		AddGroundMove("214H", "214H");
		AddGroundMove("236L", "236L");
		AddGroundMove("236M", "236M");
		AddGroundMove("236H", "236H");

		
		AddGroundMove("LS", "GRAB", MB_HELD);

		
		AddGroundMove("2L", "N2P");
		AddGroundMove("2M", "N2S");
		AddGroundMove("2H", "N2H");
		AddGroundMove("L", "N2P", MB_CROUCHING);
		AddGroundMove("M", "N2S", MB_CROUCHING);
		AddGroundMove("H", "N2H", MB_CROUCHING);

		
		AddGroundMove("L", "N5P", MB_STANDING);
		AddGroundMove("M", "N5S", MB_STANDING);
		AddGroundMove("H", "N5H", MB_STANDING);

		
		AddGroundMove("656", "RUN", MB_DIRECT);
		AddGroundMove("454", "BACKDASH", MB_DIRECT | MB_HOLD_BACK);

		
		AddAirMove("L", "J5P");
		AddAirMove("M", "J5S");
		AddAirMove("H", "J5H");
	}

	void BuildMoveList() {
		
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

	bool TryMove(MoveBinding b) {
		if ((b.flags & MB_SUPER) && superMeter < 0.5) return false;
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
