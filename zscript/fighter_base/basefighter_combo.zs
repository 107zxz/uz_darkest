class ComboSequence {
	const MAX_CHAINS = 3;

	int chain;
	Array<Name> usedMoves;
	int hits;
	
	float proration;
	
	static ComboSequence Init(float proration) {
		ComboSequence ret = New('ComboSequence');
		
		ret.proration = proration;
		
		return ret;
	}
	
	bool CanDoMove(Name move) {
		int tempChain = chain;
		for (int i=0; i<usedMoves.Size(); i++) {
			if (usedMoves[i] == move) {
				// Move already used! Bump if I can
				tempChain += 1;
				if (tempChain >= MAX_CHAINS) return false;
				
				return true;
			}
		}
		
		return true;
	}
	
	void AddMoveToCombo(Name move, float scaleProration) {
		for (int i=0; i<usedMoves.Size(); i++) {
			if (usedMoves[i] == move) {
				// Move already used! Bump if I can
				chain += 1;
				
				usedMoves.Clear();
			}
		}
		
		proration *= scaleProration;
		
		hits += 1;
		usedMoves.Push(move);
	}
}