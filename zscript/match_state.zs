class MatchState {
	enum EPhase {
		PHASE_FIGHT,      
		PHASE_KO,         
		PHASE_MATCHOVER   
	}

	const KO_HEALTH = 18;      
	const KO_FRAMES = 154;     
	const INTRO_FRAMES = 31;   
	const ROUNDS_TO_WIN = 2;

	int phase;
	int phaseFrame;            
	int rounds[2];             
	bool rematch[2];           
	int superFreeze;           // frames left with both fighters stopped
	bool superFlash;           // superflash camera and dim are on
	int superOwner;            // pIdx of the last fighter to start a super
	State superMove;           // first state of that super
	vector2 superOffset;       // camera offset from its owner: X in world space, Y up
	double superFov;

	void Begin(int newPhase, int frame) {
		phase = newPhase;
		phaseFrame = frame;
	}

	void CopyFrom(MatchState o) {
		phase = o.phase;
		phaseFrame = o.phaseFrame;
		superFreeze = o.superFreeze;
		superFlash = o.superFlash;
		superOwner = o.superOwner;
		superMove = o.superMove;
		superOffset = o.superOffset;
		superFov = o.superFov;
		for (int p = 0; p < 2; p++) {
			rounds[p] = o.rounds[p];
			rematch[p] = o.rematch[p];
		}
	}

	
	
	clearscope int Winner() const {
		bool won0 = rounds[0] >= ROUNDS_TO_WIN;
		bool won1 = rounds[1] >= ROUNDS_TO_WIN;
		if (won0 == won1) return -1;
		return won0 ? 0 : 1;
	}

	bool Equals(MatchState o) {
		return phase == o.phase && phaseFrame == o.phaseFrame && superFreeze == o.superFreeze &&
			superFlash == o.superFlash && superOwner == o.superOwner && superMove == o.superMove &&
			superOffset == o.superOffset && superFov == o.superFov &&
			rounds[0] == o.rounds[0] && rounds[1] == o.rounds[1] &&
			rematch[0] == o.rematch[0] && rematch[1] == o.rematch[1];
	}

	
	
	clearscope double ScreenFade(int frame) const {
		int elapsed = frame - phaseFrame;
		if (phase == PHASE_FIGHT) {
			double fade = elapsed * 2.0 / 60;
			return fade > 1.0 ? 10.0 : fade;
		}
		if (phase == PHASE_KO)
			return 10.0 - elapsed * 4.0 / 60;
		return 10.0;
	}
}
