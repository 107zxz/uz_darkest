extend class BaseFighter {
	BaseFighter otherP;
	int pIdx;

	// Find the two fighters and tell each which player it is and who it's
	// fighting. Called once per level load from WorldLoaded: map things only
	// get their angle after BeginPlay, and before any of them has ticked.
	// Player 2 is the fighter placed facing left (angle 180). If the map has
	// more than one fighter per side, the first found is that player's; the
	// rest still get an opponent so they can tick on their own.
	static void PairFighters(out BaseFighter f0, out BaseFighter f1) {
		FighterStart s0 = null;
		FighterStart s1 = null;
		f0 = null;
		f1 = null;
		ThinkerIterator it = ThinkerIterator.Create("FighterStart");
		
		FighterStart s;
		while (s = FighterStart(it.Next())) {
			s.pIdx = s.Angle == 180 ? 1 : 0;
			if (s.pIdx == 0 && !s0) s0 = s;
			else if (s.pIdx == 1 && !s1) s1 = s;
		}

		f0 = ApplyCharacterSelect(s0, 'sv_p1fighter');
		f1 = ApplyCharacterSelect(s1, 'sv_p2fighter');

		ThinkerIterator bFit = ThinkerIterator.Create("BaseFighter");
		BaseFighter f;
		while (f = BaseFighter(bFit.Next()))
			f.otherP = f.pIdx == 0 ? f1 : f0;

		// Player 2's blue translation is disabled:
		// A_SetTranslation("BluueAbbey");
	}

	// ---- Character select ---------------------------------------------------

	// sv_p1fighter / sv_p2fighter value -> class. Must match the
	// FighterOptions list in menudef.txt. Unknown values get the default.
	static class<BaseFighter> FighterClassFor(int choice) {
		switch (choice) {
		case 1: return 'Lilya';
		case 2: return 'Fetch';
		case 3: return 'Mishka';
		}
		return 'Abbey';
	}

	static class<BaseFighter> ChosenClass(Name cvarName) {
		CVar v = CVar.FindCVar(cvarName);
		return FighterClassFor(v ? v.GetInt() : 0);
	}

	// Swap a player's placed fighter for the one picked in the menu, at the
	// same spot and facing. The map's fighters only mark where the players
	// start; which class they are doesn't matter. These are server cvars and this runs at level
	// load, so every peer spawns the same fighters. A change takes effect on
	// the next map start (Reset Positions).
	static BaseFighter ApplyCharacterSelect(FighterStart placed, Name cvarName) {
		if (!placed) return null;
		class<BaseFighter> cls = ChosenClass(cvarName);

		BaseFighter chosen = BaseFighter(Actor.Spawn(cls, placed.Pos));
		chosen.Angle = placed.Angle;
		chosen.pIdx = placed.pIdx;
		placed.Destroy();
		return chosen;
	}
}
