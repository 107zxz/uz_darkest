extend class BaseFighter {
	BaseFighter otherP;
	int pIdx;

	
	
	
	
	
	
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

		
		
	}

	

	
	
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
