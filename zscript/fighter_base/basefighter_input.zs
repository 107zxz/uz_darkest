const BT_LIGHT = BT_ATTACK;
const BT_MEDIUM = BT_ALTATTACK;
const BT_HEAVY = BT_USE;
const BT_SPECIAL = BT_RELOAD;
const BT_UP = BT_FORWARD;
const BT_DOWN = BT_BACK;

// Local Multiplayer
const BT_P2_LIGHT = BT_ZOOM;
const BT_P2_MEDIUM = BT_USER2;
const BT_P2_HEAVY = BT_USER3;
const BT_P2_SPECIAL = BT_USER4;
const BT_P2_UP = BT_JUMP;
const BT_P2_DOWN = BT_TURN180;

const BT_MOVECANCEL = BT_USER1;

// Input history length. Only this many entries are ever read.
const FIGHTER_INPUT_HISTORY = 27;


// TODO: Clear all BUTTONS from the input queue when a move starts

extend class BaseFighter {
    int bt_left;
    int bt_right;
    
    // Only the newest BUF_LEN_ACTIONABLE entries are ever read, so that is all
    // the history kept (and all a rollback snapshot has to copy).
    const BUF_LEN_ACTIONABLE = FIGHTER_INPUT_HISTORY;
    const BUF_LEN = BUF_LEN_ACTIONABLE;
    int inputQueue[BUF_LEN];

    // This frame's buttons. Written by the match simulation (RollbackSession)
    // before either fighter ticks, so each fighter reads the other's input for
    // the same frame no matter which one ticks first.
    int currentInput;

	void InputPostBeginPlay() {
	
	}

	void SetFrameInput(int buttons) {
		currentInput = buttons;
	}
	
	void InputTick() {
		bt_left = BT_MOVELEFT;
		bt_right = BT_MOVERIGHT;
		if (bXFLIP) {
			bt_left = BT_MOVERIGHT;
			bt_right = BT_MOVELEFT;
		}
	
		HandleInput();
	}
	
	bool ButtonPressed(int btn) {
		return currentInput & btn;
	}

	int GetCurrentInput() {
		return currentInput;
	}

	// Player 2's buttons when both fighters share player 0's controls.
	static int MapLocalCoopInput(int p1Buttons) {
		int buttons = 0;
		if (p1Buttons & BT_P2_LIGHT) buttons |= BT_LIGHT;
		if (p1Buttons & BT_P2_MEDIUM) buttons |= BT_MEDIUM;
		if (p1Buttons & BT_P2_HEAVY) buttons |= BT_HEAVY;
		if (p1Buttons & BT_P2_SPECIAL) buttons |= BT_SPECIAL;
		if (p1Buttons & BT_MOVEUP) buttons |= BT_UP;
		if (p1Buttons & BT_MOVEDOWN) buttons |= BT_DOWN;
		if (p1Buttons & BT_SPEED) buttons |= BT_MOVELEFT;
		if (p1Buttons & BT_STRAFE) buttons |= BT_MOVERIGHT;
		return buttons;
	}
	
	void HandleInput() {
        // Add to input queue
        for (int i = BUF_LEN-1; i > 0; i--) {
            inputQueue[i] = inputQueue[i-1];
        }
        inputQueue[0] = currentInput;
    }

	// Character code of repr[i], or 0 past the end. Matching works on these
	// bytes rather than one-character substrings: this runs thousands of times
	// per frame during a rollback replay, and strings allocate.
	static int InputCodeAt(String repr, int i) {
		if (i >= int(repr.Length())) return 0;
		int code = repr.ByteAt(i);
		if (code >= 0x61 && code <= 0x7A) code -= 0x20; // a-z -> A-Z
		return code;
	}

	bool InputHasCode(int code, int input) {
		switch (code) {
		case 0x31: return (input & BT_DOWN) && (input & bt_left);                                // 1
		case 0x32: return input & BT_DOWN;                                                       // 2
		case 0x33: return (input & BT_DOWN) && (input & bt_right);                               // 3
		case 0x34: return (input & bt_left) && !(input & BT_UP) && !(input & BT_DOWN);           // 4
		case 0x35: return !(input & BT_DOWN) && !(input & BT_UP) && !(input & bt_left) && !(input & bt_right); // 5
		case 0x36: return (input & bt_right) && !(input & BT_UP) && !(input & BT_DOWN);          // 6
		case 0x37: return (input & BT_UP) && (input & bt_left);                                  // 7
		case 0x38: return input & BT_UP;                                                         // 8
		case 0x39: return (input & BT_UP) && (input & bt_right);                                 // 9
		case 0x4C: return input & BT_LIGHT;                                                      // L
		case 0x4D: return input & BT_MEDIUM;                                                     // M
		case 0x48: return input & BT_HEAVY;                                                      // H
		case 0x53: return input & BT_SPECIAL;                                                    // S
		}
		return false;
	}
	
	bool ButtonInInput(String button, int input) {
		if (button.Length() != 1) return false;
		return InputHasCode(InputCodeAt(button, 0), input);
    }
    
    bool ButtonDown(string repr) {
        return ButtonInInput(repr, inputQueue[0]);
    }
	
	
	bool CheckSpecialInput(String repr) {
	
        int matching = 0;
        int reprLength = int(repr.Length());
		int lastMatchingDir = 0;
		int code = InputCodeAt(repr, 0);

        for (int b = BUF_LEN_ACTIONABLE-2; b >= 0; b--) {
		
            while (
                (
                    InputHasCode(code, inputQueue[b]) &&
                    !InputHasCode(code, inputQueue[b+1])
                ) || (
					reprLength > 3 &&
					!InputHasCode(code, inputQueue[b]) &&
                    InputHasCode(code, inputQueue[b+1])
				)
            ) {
				if (inputQueue[b+1] & BT_MOVECANCEL) break;
				
				if (matching < reprLength-1)
					lastMatchingDir = code;
				
				matching += 1;
				code = InputCodeAt(repr, matching);
			}
            
            if (matching >= reprLength && (reprLength < 4 || InputHasCode(lastMatchingDir, inputQueue[0]))) {
				
				inputQueue[1] = BT_MOVECANCEL;
				for (int i = 2;i<BUF_LEN_ACTIONABLE;i++)
					inputQueue[i] = 0;
				
				// Since we've cancelled, no need to keep the window open
				canceltics = 0;
                return true;
            }
        }
        
        return false;
    }
	
	String buttonString(int buttons) {
        int leftBtn = BT_MOVELEFT;
        int rightBtn = BT_MOVERIGHT;
        if (consoleplayer > 0) {
            leftBtn = BT_MOVERIGHT;
            rightBtn = BT_MOVELEFT;
        }

        String buttonText = "";
        if (buttons & BT_DOWN) {
            if (buttons & rightBtn) buttonText = buttonText .. "3";
            else if (buttons & leftBtn) buttonText = buttonText .. "1";
            else buttonText = buttonText .. "2";
        } else if (buttons & BT_UP) {
            if (buttons & rightBtn) buttonText = buttonText .. "9";
            else if (buttons & leftBtn) buttonText = buttonText .. "7";
            else buttonText = buttonText .. "8";
        } else if (buttons & rightBtn) buttonText = buttonText .. "6";
        else if (buttons & leftBtn) buttonText = buttonText .. "4";
        else buttonText = buttonText .. "5";
        if (buttons & BT_LIGHT) buttonText = buttonText .. "L";
        if (buttons & BT_MEDIUM) buttonText = buttonText .. "M";
        if (buttons & BT_HEAVY) buttonText = buttonText .. "H";
		if (buttons & BT_MOVECANCEL) buttonText = buttonText .. "--------";
        return buttonText;
    }
}