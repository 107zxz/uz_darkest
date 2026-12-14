// Round and match progress. Part of the rollback simulation: RollbackSession
// advances it once per frame after the fighters, and saves and restores it
// with them, so a KO or round result decided on a guessed frame is undone
// like anything else. The status bar only reads it.
class MatchState {
	enum EPhase {
		PHASE_FIGHT,      // round in progress (starts with the fade-in)
		PHASE_KO,         // someone is below KO_HEALTH; fading out
		PHASE_MATCHOVER   // a player has won the match; waiting for rematch
	}

	const KO_HEALTH = 18;      // below this a fighter falls (see MovesTick)
	const KO_FRAMES = 154;     // fade-out length; matches the old UI timing
	const INTRO_FRAMES = 31;   // fade-in length
	const ROUNDS_TO_WIN = 2;

	int phase;
	int phaseFrame;            // frame the phase started
	int rounds[2];             // by pIdx
	bool rematch[2];           // by pIdx

	void Begin(int newPhase, int frame) {
		phase = newPhase;
		phaseFrame = frame;
	}

	void CopyFrom(MatchState o) {
		phase = o.phase;
		phaseFrame = o.phaseFrame;
		for (int p = 0; p < 2; p++) {
			rounds[p] = o.rounds[p];
			rematch[p] = o.rematch[p];
		}
	}

	// pIdx of the player who won the match, or -1 if nobody has (yet) or
	// both reached ROUNDS_TO_WIN on the same double KO.
	clearscope int Winner() const {
		bool won0 = rounds[0] >= ROUNDS_TO_WIN;
		bool won1 = rounds[1] >= ROUNDS_TO_WIN;
		if (won0 == won1) return -1;
		return won0 ? 0 : 1;
	}

	bool Equals(MatchState o) {
		return phase == o.phase && phaseFrame == o.phaseFrame &&
			rounds[0] == o.rounds[0] && rounds[1] == o.rounds[1] &&
			rematch[0] == o.rematch[0] && rematch[1] == o.rematch[1];
	}

	// The old status bar's screenFadeIn value for a frame: 0 is fully black,
	// 1 and up fully open. Kept so its drawing code stays unchanged.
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
