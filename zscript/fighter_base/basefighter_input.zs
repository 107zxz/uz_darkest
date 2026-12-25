const BT_LIGHT = BT_ATTACK;
const BT_MEDIUM = BT_ALTATTACK;
const BT_HEAVY = BT_USE;
const BT_SPECIAL = BT_RELOAD;
const BT_UP = BT_FORWARD;
const BT_DOWN = BT_BACK;


const BT_P2_LIGHT = BT_ZOOM;
const BT_P2_MEDIUM = BT_USER2;
const BT_P2_HEAVY = BT_USER3;
const BT_P2_SPECIAL = BT_USER4;

const BT_MOVECANCEL = BT_USER1;


const FIGHTER_INPUT_HISTORY = 48;

// How far back ordinary moves look
const INPUT_BUFFER = 27;

extend class BaseFighter {
    int bt_left;
    int bt_right;
    
    int inputQueue[FIGHTER_INPUT_HISTORY];

    int currentInput;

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
        
        for (int i = FIGHTER_INPUT_HISTORY-1; i > 0; i--) {
            inputQueue[i] = inputQueue[i-1];
        }
        inputQueue[0] = currentInput;
    }

	
	
	
	static int InputCodeAt(String repr, int i) {
		if (i >= int(repr.Length())) return 0;
		int code = repr.ByteAt(i);
		if (code >= 0x61 && code <= 0x7A) code -= 0x20; 
		return code;
	}

	bool InputHasCode(int code, int input) {
		switch (code) {
		case 0x31: return (input & BT_DOWN) && (input & bt_left);                                
		case 0x32: return input & BT_DOWN;                                                       
		case 0x33: return (input & BT_DOWN) && (input & bt_right);                               
		case 0x34: return (input & bt_left) && !(input & BT_UP) && !(input & BT_DOWN);           
		case 0x35: return !(input & BT_DOWN) && !(input & BT_UP) && !(input & bt_left) && !(input & bt_right); 
		case 0x36: return (input & bt_right) && !(input & BT_UP) && !(input & BT_DOWN);          
		case 0x37: return (input & BT_UP) && (input & bt_left);                                  
		case 0x38: return input & BT_UP;                                                         
		case 0x39: return (input & BT_UP) && (input & bt_right);                                 
		case 0x4C: return input & BT_LIGHT;                                                      
		case 0x4D: return input & BT_MEDIUM;                                                     
		case 0x48: return input & BT_HEAVY;                                                      
		case 0x53: return input & BT_SPECIAL;                                                    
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
		
		// Long motions (62146S, 236236S) get the whole history
		bool longMotion = reprLength > 4;
		bool dash = repr == "656" || repr == "454";

        for (int b = (longMotion ? FIGHTER_INPUT_HISTORY : INPUT_BUFFER) - 2; b >= 0; b--) {
		
			// Going through down is a motion, not a dash. Otherwise 236 5 236 would run.
			if (dash && (inputQueue[b] & BT_DOWN)) {
				matching = 0;
				code = InputCodeAt(repr, 0);
				continue;
			}
		
			// In long motions a release only counts for the first direction, which may have been held
			// since before the motion. Otherwise a single 236 would match both halves of 236236.
            while (
                (
                    InputHasCode(code, inputQueue[b]) &&
                    !InputHasCode(code, inputQueue[b+1])
                ) || (
					reprLength > 3 && (!longMotion || matching == 0) &&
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
				// The longer history is for the motion, not for buffering the button
				if (b > INPUT_BUFFER - 2) return false;
				
				inputQueue[1] = BT_MOVECANCEL;
				for (int i = 2;i<FIGHTER_INPUT_HISTORY;i++)
					inputQueue[i] = 0;
				
				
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