extend class BaseFighter {
	BaseFighter otherP;
	int pIdx;

	void ContextPostBeginPlay() {
		pIdx = 0;
		if (Angle == 180) {
			pIdx = 1;
			
			
			// Player 2 uses the blue translation.
// 			A_SetTranslation("BluueAbbey");
		}
		
		// TODO: DEBUG CODE: REMOVE THIS
		ThinkerIterator pFinder = ThinkerIterator.Create("BaseFighter");
		BaseFighter mo;
		while (mo = BaseFighter(pFinder.Next())) {
			if (180 - mo.Angle == Angle) {
				otherP = mo;
				break;
			}
		}
	}
}