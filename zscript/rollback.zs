class RollbackSession play {
	const SNAPSHOT_FRAMES = 32;   
	const SNAPSHOT_SLOTS = 64;    
	const MAX_SPECULATION = 30;   
	const COMMAND_HISTORY = 128;  
	const COMMAND_SLOTS = 256;    
	const MAX_INPUT_DELAY = 8;

	BaseFighter fighters[2];
	FighterSnapshot snapshots[SNAPSHOT_SLOTS];  
	int usedInput[SNAPSHOT_SLOTS];               

	
	MatchState match;
	MatchState matchSnapshots[SNAPSHOT_FRAMES];
	
	FighterSnapshot roundStart[2];

	
	int commandButtons[COMMAND_SLOTS];           
	int nextCommand[2];       
	int lastKnownInput[2];    
	
	
	bool engineStream[2];
	bool laggedLocalCoop;     

	int ticDup;
	int inputDelay;
	int firstCommand;         
	bool started;
	bool speculationEnabled;  
	bool logRollbacks;        

	
	
	const MAX_SYNC_TEST = 16;
	int syncTestFrames;
	int syncTestStart;
	int syncTestFailures;
	FighterSnapshot syncCheck[2];
	MatchState syncMatch;
	
	Array<int> segFrame;
	Array<int> segOffset;
	int lastWorldTic;         
	int worldFrame;           

	int simFrame;             
	int confirmedFrame;       
	int presentedFrame;       
	int currentFrame;
	
	int rollbackCount;
	int lastRollbackFrames;

	Array<FighterHitEffect> effects;  
	Array<NetworkedProjectile> projectiles;
	int shakeStart;
	int shakeEnd;
	int shakeIntensity;

	
	
	static RollbackSession Create(BaseFighter fighter0, BaseFighter fighter1) {
		if (!fighter0 || !fighter1) return null;
		
		RollbackSession s = New('RollbackSession');
		s.fighters[0] = fighter0;
		s.fighters[1] = fighter1;
		for (int i = 0; i < SNAPSHOT_SLOTS; i++)
			s.snapshots[i] = New('FighterSnapshot');
		for (int i = 0; i < SNAPSHOT_FRAMES; i++)
			s.matchSnapshots[i] = New('MatchState');
		s.match = New('MatchState');
		s.roundStart[0] = New('FighterSnapshot');
		s.roundStart[1] = New('FighterSnapshot');

		s.ticDup = max(1, players[consoleplayer].GetTicDup());
		CVar delayVar = CVar.FindCVar('sv_inputdelay');
		s.inputDelay = delayVar ? clamp(delayVar.GetInt(), 0, MAX_INPUT_DELAY) : 0;

		CVar debugVar = CVar.FindCVar('cl_debugrollback');
		bool debugRemote = !multiplayer && debugVar && debugVar.GetInt() > 0;
		s.engineStream[0] = true;
		s.engineStream[1] = playeringame[1] || debugRemote;
		s.laggedLocalCoop = debugRemote && !playeringame[1];
		s.logRollbacks = debugVar && debugVar.GetInt() > 0;

		CVar syncVar = CVar.FindCVar('cl_rollbacksynctest');
		if (!multiplayer && syncVar && syncVar.GetInt() > 0) {
			s.syncTestFrames = min(syncVar.GetInt(), MAX_SYNC_TEST);
			s.syncCheck[0] = New('FighterSnapshot');
			s.syncCheck[1] = New('FighterSnapshot');
			s.syncMatch = New('MatchState');
		}

		fighter0.session = s;
		fighter1.session = s;
		return s;
	}

	void Detach() {
		for (int p = 0; p < 2; p++)
			if (fighters[p]) fighters[p].session = null;
		started = false;
	}

	

	void WorldTick() {
		int worldTic = players[consoleplayer].GetWorldTic();
		if (!started) Start(worldTic);
		else if (worldTic > lastWorldTic + 1) SkipPausedTics(worldTic - lastWorldTic - 1);
		lastWorldTic = worldTic;
		worldFrame = worldTic - CurrentOffset();
		Update(worldFrame + 1);
	}

	void NetUpdate() {
		speculationEnabled = true;
		if (started) Update(simFrame);
	}

	

	void Start(int worldTic) {
		simFrame = worldTic;
		confirmedFrame = worldTic;
		presentedFrame = worldTic;
		currentFrame = worldTic;
		firstCommand = worldTic / ticDup;
		segFrame.Clear();
		segOffset.Clear();
		segFrame.Push(worldTic);
		segOffset.Push(0);
		lastWorldTic = worldTic;
		worldFrame = worldTic;
		for (int p = 0; p < 2; p++) {
			nextCommand[p] = firstCommand;
			lastKnownInput[p] = 0;
		}
		shakeStart = -1;
		shakeEnd = -1;
		
		
		roundStart[0].Capture(fighters[0]);
		roundStart[1].Capture(fighters[1]);
		match.Begin(MatchState.PHASE_FIGHT, worldTic);

		syncTestStart = worldTic;
		started = true;
	}

	void Update(int requiredFrame) {
		if (!fighters[0] || !fighters[1]) {
			Detach();
			return;
		}

		PollCommands();
		VerifyPredictions();

		int target = requiredFrame;
		if (speculationEnabled && consoleplayer < 2) {
			int localFrames = (nextCommand[consoleplayer] + inputDelay) * ticDup - CurrentOffset();
			int window = min(confirmedFrame, worldFrame + 1) + MAX_SPECULATION;
			target = max(target, min(localFrames, window));
		}
		Advance(target);
		if (syncTestFrames > 0) RunSyncTest();
		PruneEffects();
		PruneProjectiles();
		PruneSegments(); 
	}

	int InputTic(int frame) {
		return (frame + FrameOffset(frame)) / ticDup - inputDelay;
	}
	
	int FrameOffset(int frame) {
		for (int i = segFrame.Size() - 1; i > 0; i--)
			if (frame >= segFrame[i]) return segOffset[i];
		return segOffset[0];
	}

	int CurrentOffset() {
		return segOffset[segOffset.Size() - 1];
	}
	
	int RewindLimit() {
		return min(confirmedFrame, worldFrame + 1) - syncTestFrames;
	}
	
	void SkipPausedTics(int gap) {
		int resumeFrame = worldFrame + 1;
		int oldTic = InputTic(resumeFrame);
		segFrame.Push(resumeFrame);
		segOffset.Push(CurrentOffset() + gap);
		int newTic = InputTic(resumeFrame);
		
		for (int p = 0; p < 2; p++)
			if (nextCommand[p] >= oldTic) nextCommand[p] = max(nextCommand[p], newTic);

		if (simFrame > resumeFrame) {
			RollbackTo(resumeFrame);
			confirmedFrame = min(confirmedFrame, resumeFrame);
		}
	}

	void PruneSegments() {
		int limit = RewindLimit();
		while (segFrame.Size() > 1 && segFrame[1] <= limit) {
			segFrame.Delete(0);
			segOffset.Delete(0);
		}
	}

	bool HasInput(int p, int commandTic) {
		return commandTic < nextCommand[p];
	}

	int InputAt(int p, int commandTic) {
		if (commandTic < firstCommand) return 0;
		return commandButtons[(commandTic % COMMAND_HISTORY) * 2 + p];
	}
	
	void PollCommands() {
		int limit = InputTic(confirmedFrame) + COMMAND_HISTORY;
		for (int p = 0; p < 2; p++) {
			if (!engineStream[p]) continue;
			FillLostCommands(p, limit);
			while (nextCommand[p] < limit && players[p].HasCommandAtTic(nextCommand[p])) {
				int commandTic = nextCommand[p];
				int buttons;
				if (p == 1 && laggedLocalCoop) {
					if (!HasInput(0, commandTic)) break;
					buttons = BaseFighter.MapLocalCoopInput(InputAt(0, commandTic));
				} else {
					buttons = players[p].GetCommandButtonsAtTic(commandTic);
				}
				StoreCommand(p, commandTic, buttons);
			}
		}
	}
	
	void FillLostCommands(int p, int limit) {
		int nowTic = players[consoleplayer].GetCommandTic();
		int next = nextCommand[p];
		if (next >= nowTic || players[p].HasCommandAtTic(next) || !players[p].HasCommandAtTic(nowTic))
			return;
		for (int t = max(next, nowTic - COMMAND_HISTORY); t < nowTic && t < limit; t++)
			StoreCommand(p, t, 0);
	}
	
	void StoreCommand(int p, int commandTic, int buttons) {
		RecordCommand(p, commandTic, buttons);
		if (p == 0 && !engineStream[1])
			RecordCommand(1, commandTic, BaseFighter.MapLocalCoopInput(buttons));
	}

	void RecordCommand(int p, int commandTic, int buttons) {
		commandButtons[(commandTic % COMMAND_HISTORY) * 2 + p] = buttons;
		lastKnownInput[p] = buttons;
		nextCommand[p] = commandTic + 1;
	}

	void VerifyPredictions() {
		while (confirmedFrame < simFrame) {
			int frame = confirmedFrame;
			int commandTic = InputTic(frame);
			if (!HasInput(0, commandTic) || !HasInput(1, commandTic)) return;

			int slot = (frame % SNAPSHOT_FRAMES) * 2;
			if (InputAt(0, commandTic) != usedInput[slot] || InputAt(1, commandTic) != usedInput[slot + 1]) {
				RollbackTo(frame);
				return;
			}
			confirmedFrame++;
		}
	}

	void RollbackTo(int frame) {
		int slot = (frame % SNAPSHOT_FRAMES) * 2;
		snapshots[slot].Restore(fighters[0]);
		snapshots[slot + 1].Restore(fighters[1]);
		match.CopyFrom(matchSnapshots[frame % SNAPSHOT_FRAMES]);

		lastRollbackFrames = simFrame - frame;
		rollbackCount++;
		simFrame = frame;

		for (int i = 0; i < effects.Size(); i++) {
			FighterHitEffect e = effects[i];
			if (e && e.bornFrame >= frame) e.pendingReplay = true;
		}

		// Restoring the snapshots hid these; the replay reuses them if they spawn again
		for (int i = 0; i < projectiles.Size(); i++) {
			NetworkedProjectile p = projectiles[i];
			if (p && p.bornFrame >= frame) p.pendingReplay = true;
		}

		if (shakeStart >= frame) {
			shakeStart = -1;
			shakeEnd = -1;
		}

		if (logRollbacks)
			Console.Printf("Rollback: replaying %d frames from %d\n", lastRollbackFrames, frame);
	}

	void Advance(int target) {
		while (simFrame < target) {
			int frame = simFrame;
			int commandTic = InputTic(frame);
			bool has0 = HasInput(0, commandTic);
			bool has1 = HasInput(1, commandTic);
			int input0 = has0 ? InputAt(0, commandTic) : lastKnownInput[0];
			int input1 = has1 ? InputAt(1, commandTic) : lastKnownInput[1];
			bool confirmed = has0 && has1 && frame == confirmedFrame;

			if (!confirmed && frame - confirmedFrame >= MAX_SPECULATION) break;
			
			if (!confirmed || frame > worldFrame || syncTestFrames > 0) {
				int slot = (frame % SNAPSHOT_FRAMES) * 2;
				snapshots[slot].Capture(fighters[0]);
				snapshots[slot + 1].Capture(fighters[1]);
				matchSnapshots[frame % SNAPSHOT_FRAMES].CopyFrom(match);
				usedInput[slot] = input0;
				usedInput[slot + 1] = input1;
			}

			RunFrame(frame, input0, input1);
			simFrame = frame + 1;
			if (confirmed) confirmedFrame = simFrame;
		}
		presentedFrame = max(presentedFrame, simFrame);
	}
	
	void RunSyncTest() {
		if (simFrame != confirmedFrame) return;
		int end = simFrame;
		int from = end - syncTestFrames;
		if (from < syncTestStart) return;

		syncCheck[0].Capture(fighters[0]);
		syncCheck[1].Capture(fighters[1]);
		syncMatch.CopyFrom(match);
		RollbackTo(from);
		confirmedFrame = from;
		Advance(end);

		for (int p = 0; p < 2; p++) {
			String field = syncCheck[p].Mismatch(fighters[p]);
			if (field != "") {
				syncTestFailures++;
				Console.Printf("\cgRollback sync test FAILED: player %d %s differs after replaying frames %d-%d\n",
					p + 1, field, from, end - 1);
			}
		}
		if (!syncMatch.Equals(match)) {
			syncTestFailures++;
			Console.Printf("\cgRollback sync test FAILED: match state differs after replaying frames %d-%d\n", from, end - 1);
		}
	}

	void RunFrame(int frame, int input0, int input1) {
		currentFrame = frame;
		
		
		fighters[0].SetFrameInput(input0);
		fighters[1].SetFrameInput(input1);
		
		// Super freeze: only inputs advance, so moves can still be buffered
		if (match.superFreeze > 0) {
			match.superFreeze--;
			for (int p = 0; p < 2; p++) {
				fighters[p].ClearInterpolation();
				fighters[p].InputTick();
			}
			return;
		}
		
		
		fighters[0].SimPhysicsStep();
		fighters[1].SimPhysicsStep();
		fighters[0].SimStateStep();
		fighters[1].SimStateStep();
		
		// In case the super was interrupted, or never called EndSuperFlash()
		if (match.superFlash) {
			BaseFighter owner = fighters[match.superOwner];
			if (!owner.InStateSequence(owner.curstate, match.superMove)) match.superFlash = false;
		}
		StepMatch(frame, input0, input1);
	}
	
	void StepMatch(int frame, int input0, int input1) {
		bool down0 = fighters[0].Health < MatchState.KO_HEALTH;
		bool down1 = fighters[1].Health < MatchState.KO_HEALTH;

		switch (match.phase) {
		case MatchState.PHASE_FIGHT:
			if (down0 || down1) match.Begin(MatchState.PHASE_KO, frame);
			break;

		case MatchState.PHASE_KO:
			if (!down0 && !down1) {
				match.Begin(MatchState.PHASE_FIGHT, frame - MatchState.INTRO_FRAMES);
			} else if (frame - match.phaseFrame >= MatchState.KO_FRAMES) {
				if (down1) match.rounds[0]++;
				if (down0) match.rounds[1]++;
				if (match.rounds[0] >= MatchState.ROUNDS_TO_WIN || match.rounds[1] >= MatchState.ROUNDS_TO_WIN) {
					match.rematch[0] = false;
					match.rematch[1] = false;
					match.Begin(MatchState.PHASE_MATCHOVER, frame);
				} else {
					StartRound(frame);
				}
			}
			break;

		case MatchState.PHASE_MATCHOVER:
			if (input0 & BT_LIGHT) match.rematch[0] = true;
			if (input1 & BT_LIGHT) match.rematch[1] = true;
			if (match.rematch[0] && match.rematch[1]) {
				match.rounds[0] = 0;
				match.rounds[1] = 0;
				match.rematch[0] = false;
				match.rematch[1] = false;
				StartRound(frame);
			}
			break;
		}
	}

	
	
	void StartRound(int frame) {
		roundStart[0].Restore(fighters[0]);
		roundStart[1].Restore(fighters[1]);
		match.Begin(MatchState.PHASE_FIGHT, frame + 1);
	}


	

	void SpawnHitEffect(class<FighterHitEffect> cls, vector3 pos, BaseFighter source, BaseFighter victim) {
		if (currentFrame < presentedFrame) {
			
			
			for (int i = 0; i < effects.Size(); i++) {
				FighterHitEffect e = effects[i];
				if (e && e.pendingReplay && e.bornFrame == currentFrame &&
					e.ownerIdx == source.pIdx && e.GetClass() == cls) {
					e.pendingReplay = false;
					e.PlaceHitEffect(pos, source, victim);
					return;
				}
			}
		}

		FighterHitEffect e = FighterHitEffect(Actor.SpawnClientSide(cls, pos));
		if (!e) return;
		e.bornFrame = currentFrame;
		e.ownerIdx = source.pIdx;
		e.InitializeHitEffect(source, victim);
		effects.Push(e);
	}

	void PruneEffects() {
		int rewindLimit = RewindLimit();
		for (int i = effects.Size() - 1; i >= 0; i--) {
			FighterHitEffect e = effects[i];
			if (!e) {
				effects.Delete(i);        
			} else if (e.pendingReplay) {
				if (e.bornFrame < simFrame) {
					e.Destroy();          
					effects.Delete(i);
				}
			} else if (e.bornFrame < rewindLimit) {
				effects.Delete(i);        
			}
		}
	}

	void SpawnProjectile(class<NetworkedProjectile> cls, vector3 pos, BaseFighter source) {
		NetworkedProjectile proj;
		for (int i = 0; i < projectiles.Size() && !proj; i++) {
			NetworkedProjectile p = projectiles[i];
			if (p && p.pendingReplay && p.bornFrame == currentFrame &&
				p.source == source && p.GetClass() == cls) proj = p;
		}

		bool reused = proj != null;
		if (!reused) {
			proj = NetworkedProjectile(Actor.SpawnClientSide(cls, pos));
			if (!proj) return;
			proj.networked = true;
			proj.bornFrame = currentFrame;
			projectiles.Push(proj);
		}
		proj.Launch(source, pos, reused);
		if (proj && !proj.expired) source.ownedProjectiles.Push(proj);
	}

	void PruneProjectiles() {
		int rewindLimit = RewindLimit();
		for (int i = projectiles.Size() - 1; i >= 0; i--) {
			NetworkedProjectile p = projectiles[i];
			// Either the replay never spawned it again, or it ended too long ago to be rolled back to
			bool finished = p && (p.pendingReplay ? p.bornFrame < simFrame : p.expired && p.endFrame < rewindLimit);
			if (finished) p.Destroy();
			if (!p || finished) projectiles.Delete(i);
		}
	}

	void TriggerShake(int intensity, int duration) {
		shakeStart = currentFrame;
		shakeEnd = currentFrame + duration;
		shakeIntensity = intensity;
	}

	
	
	vector2 ShakeOffset() {
		if (shakeStart < 0 || simFrame >= shakeEnd) return (0, 0);
		return (shakeIntensity * Noise(simFrame * 2), shakeIntensity * Noise(simFrame * 2 + 1));
	}

	static double Noise(int n) {
		int h = n * 1103515245 + 12345;
		h = (h >> 16) & 0x7FFF;
		return h / 16383.5 - 1.0;
	}

	

	clearscope int MatchPhase() const { return match.phase; }
	clearscope int RoundsWon(int p) const { return (p == 0 || p == 1) ? match.rounds[p] : 0; }
	clearscope int MatchWinner() const { return match.Winner(); }
	clearscope bool WantsRematch(int p) const { return (p == 0 || p == 1) && match.rematch[p]; }

	
	clearscope double ScreenFade() const { return match.ScreenFade(simFrame); }

	clearscope int FramesAhead() const {
		return simFrame - confirmedFrame;
	}
}
