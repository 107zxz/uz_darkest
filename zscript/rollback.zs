// Rollback netcode for the two-fighter match.
//
// The session owns the fighters' simulation. Every frame (one world tic) it
// sets both fighters' inputs and ticks them in player order; the fighters'
// own thinker ticks do nothing. It runs from two engine callbacks:
//
//   WorldTick       the frame the world is on must be simulated with
//                   confirmed inputs. Offline, this is the only caller.
//   RollbackUpdate  (modified UZDoom; netgames and cl_debugrollback) runs
//                   every scheduler pass, even while the world waits for the
//                   peer. The session uses it to simulate ahead of the world
//                   on the local player's real input and the peer's last
//                   known input.
//
// Before each speculative frame it saves both fighters into a preallocated
// snapshot ring. When the peer's real input for a frame arrives and differs
// from the guess, it restores that frame's snapshot and re-runs to where it
// was. Frames whose inputs are already confirmed take no snapshot at all.
//
// Frames count world tics (gametic) that actually ran: a pause stops the
// world but not gametic, so each pause adds its length to an offset. Frame f
// takes its input from command tic (f + offset) / ticDup - inputDelay.
// Everything that can affect the result is identical on every peer: confirmed
// commands, sv_inputdelay, ticdup, the start tic and the pauses.
// How far a peer speculates only changes what it shows in the meantime.
//
// Cosmetics follow the same rules: hit effects are client-side actors and
// are kept, moved or removed as a replay re-spawns them; screen shake is
// session state that rewinds with the frame that started it.
//
// Rounds are simulated too (MatchState, StepMatch): KOs, round wins, the
// rematch prompt and resetting the fighters for the next round all happen
// inside a frame, so they rewind and replay like a hit does.
class RollbackSession play {
	const SNAPSHOT_FRAMES = 32;   // snapshot ring, in frames
	const SNAPSHOT_SLOTS = 64;    // SNAPSHOT_FRAMES * 2 fighters
	const MAX_SPECULATION = 30;   // frames ahead of the last confirmed frame
	const COMMAND_HISTORY = 128;  // command tics of input kept per player
	const COMMAND_SLOTS = 256;    // COMMAND_HISTORY * 2 players
	const MAX_INPUT_DELAY = 8;

	BaseFighter fighters[2];
	FighterSnapshot snapshots[SNAPSHOT_SLOTS];  // [frame slot * 2 + player]
	int usedInput[SNAPSHOT_SLOTS];               // inputs each saved frame ran with

	// Rounds and match progress, rewound with the fighters.
	MatchState match;
	MatchState matchSnapshots[SNAPSHOT_FRAMES];
	// Both fighters as the level spawned them. Restoring these starts a round.
	FighterSnapshot roundStart[2];

	// Each player's commands, in arrival order.
	int commandButtons[COMMAND_SLOTS];           // [command slot * 2 + player]
	int nextCommand[2];       // first command tic not received yet
	int lastKnownInput[2];    // newest received buttons: the guess for missing ones
	// Whether a player's commands come from the engine. Otherwise player 2
	// shares player 0's controls (local versus) and is derived from them.
	bool engineStream[2];
	bool laggedLocalCoop;     // cl_debugrollback: player 2 = local P2 keys, lagged

	int ticDup;
	int inputDelay;
	int firstCommand;         // commands before this count as no buttons
	bool started;
	bool speculationEnabled;  // set once the engine calls RollbackUpdate
	bool logRollbacks;        // cl_debugrollback: print each replay

	// cl_rollbacksynctest (offline): rewind and replay every frame to check
	// that a replay reproduces the original exactly.
	const MAX_SYNC_TEST = 16;
	int syncTestFrames;
	int syncTestStart;
	int syncTestFailures;
	FighterSnapshot syncCheck[2];
	MatchState syncMatch;

	// Frames are not world tics. While the game is paused gametic keeps
	// counting (and commands keep being built) but the world doesn't tick, so
	// no frames run. Segment i maps frames from segFrame[i] on to world tic
	// frame + segOffset[i]; a new segment starts after each pause.
	Array<int> segFrame;
	Array<int> segOffset;
	int lastWorldTic;         // world tic of the latest WorldTick
	int worldFrame;           // the frame that world tic ran

	int simFrame;             // next frame to simulate
	int confirmedFrame;       // frames before this ran on confirmed inputs
	int presentedFrame;       // furthest frame ever simulated (and shown)
	int currentFrame;         // frame being simulated now

	// Stats for the debug overlay.
	int rollbackCount;
	int lastRollbackFrames;

	Array<FighterHitEffect> effects;  // effects that a rollback can still remove
	int shakeStart;
	int shakeEnd;
	int shakeIntensity;

	// Returns null unless both player slots have a fighter. The fighters then
	// tick themselves (BaseFighter.Tick).
	static RollbackSession Create() {
		BaseFighter fighter0;
		BaseFighter fighter1;
		ThinkerIterator it = ThinkerIterator.Create("BaseFighter");
		BaseFighter f;
		while (f = BaseFighter(it.Next())) {
			if (f.pIdx == 0 && !fighter0) fighter0 = f;
			else if (f.pIdx == 1 && !fighter1) fighter1 = f;
		}
		if (!fighter0 || !fighter1) return null;

		// Called from WorldLoaded, never while the engine is predicting, so
		// these allocations are safe and nothing is allocated per frame later.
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

		// cl_debugrollback (offline only) makes the engine hold back a player 2
		// command stream by that many tics. Its commands are empty, so player 2
		// instead uses the local P2 keys, released on that delayed schedule: a
		// lagged opponent on one keyboard, so mispredictions really happen.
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

	// ---- Engine callbacks --------------------------------------------------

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

	// ---- Simulation --------------------------------------------------------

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
		// The fighters haven't been simulated yet: this is how the level made
		// them, and how every round starts.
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
			// Run ahead as far as the local player's input goes, within the
			// window. Also stay within it of the world, so every frame a pause
			// could invalidate still has a snapshot (see SkipPausedTics).
			int localFrames = (nextCommand[consoleplayer] + inputDelay) * ticDup - CurrentOffset();
			int window = min(confirmedFrame, worldFrame + 1) + MAX_SPECULATION;
			target = max(target, min(localFrames, window));
		}
		Advance(target);
		if (syncTestFrames > 0) RunSyncTest();
		PruneEffects();
		PruneSegments();
	}

	int InputTic(int frame) {
		return (frame + FrameOffset(frame)) / ticDup - inputDelay;
	}

	// ---- Pauses ------------------------------------------------------------

	int FrameOffset(int frame) {
		for (int i = segFrame.Size() - 1; i > 0; i--)
			if (frame >= segFrame[i]) return segOffset[i];
		return segOffset[0];
	}

	int CurrentOffset() {
		return segOffset[segOffset.Size() - 1];
	}

	// The earliest frame a rewind can still reach: real rollbacks stop at the
	// last confirmed frame the world has also run, and the sync test goes
	// syncTestFrames further back.
	int RewindLimit() {
		return min(confirmedFrame, worldFrame + 1) - syncTestFrames;
	}

	// The world was paused for `gap` tics. They used up command tics but ran
	// no frames, so frames from here on read their input that much later.
	// gametic is the same on every peer, so they all shift identically.
	void SkipPausedTics(int gap) {
		int resumeFrame = worldFrame + 1;
		int oldTic = InputTic(resumeFrame);
		segFrame.Push(resumeFrame);
		segOffset.Push(CurrentOffset() + gap);
		int newTic = InputTic(resumeFrame);

		// Commands from oldTic up to newTic went to paused tics; no frame
		// reads them, so don't wait for them. Earlier ones still feed frames
		// before the pause that may not be confirmed yet.
		for (int p = 0; p < 2; p++)
			if (nextCommand[p] >= oldTic) nextCommand[p] = max(nextCommand[p], newTic);

		// Frames run ahead of the world before the pause used the old
		// mapping. Replay them with the new one.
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

	// Copy newly arrived commands out of the engine. Commands arrive in order,
	// so each player only ever needs checking from where it left off.
	void PollCommands() {
		// Keep every command a frame at or after confirmedFrame can still need.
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

	// Offline the engine only exposes the current command, so commands for
	// tics nobody polled are gone. After a pause the last few (input delay)
	// can still be needed; they count as no buttons.
	void FillLostCommands(int p, int limit) {
		int nowTic = players[consoleplayer].GetCommandTic();
		int next = nextCommand[p];
		if (next >= nowTic || players[p].HasCommandAtTic(next) || !players[p].HasCommandAtTic(nowTic))
			return;
		for (int t = max(next, nowTic - COMMAND_HISTORY); t < nowTic && t < limit; t++)
			StoreCommand(p, t, 0);
	}

	// Record a polled command, and player 2's copy when they share player
	// 0's controls (local versus).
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

	// Check speculative frames whose real inputs have now arrived. Roll back
	// to the first one that ran on a wrong guess.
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

		// Effects from the rewound frames stay on screen until the replay
		// either re-spawns them (and keeps them) or passes them by.
		for (int i = 0; i < effects.Size(); i++) {
			FighterHitEffect e = effects[i];
			if (e && e.bornFrame >= frame) e.pendingReplay = true;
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
			// Confirmed frames can never be rewound, so they skip the snapshot.
			// Exceptions: the sync test rewinds them on purpose, and a pause
			// rewinds any frame run ahead of the world (SkipPausedTics).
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

	// Rewind syncTestFrames confirmed frames, replay them and compare both
	// fighters with how they were. Any difference means some state isn't in
	// FighterSnapshot, or a frame doesn't depend only on that state and its
	// inputs, and real rollbacks would desync.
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
		// Both inputs first, so whichever fighter ticks first still sees the
		// other's input for this frame.
		fighters[0].SetFrameInput(input0);
		fighters[1].SetFrameInput(input1);
		// Physics for both before either state machine, so a state that moves
		// a fighter (grabs, throws, hitstun) isn't overridden by physics after.
		fighters[0].SimPhysicsStep();
		fighters[1].SimPhysicsStep();
		fighters[0].SimStateStep();
		fighters[1].SimStateStep();
		fighters[0].FlushWhiffEffect();
		fighters[1].FlushWhiffEffect();
		StepMatch(frame, input0, input1);
	}

	// ---- Rounds ------------------------------------------------------------

	// Advance the round and match from this frame's result. Runs after the
	// fighters, and like them only reads simulation state and inputs, so it
	// rewinds and replays with everything else.
	void StepMatch(int frame, int input0, int input1) {
		bool down0 = fighters[0].Health < MatchState.KO_HEALTH;
		bool down1 = fighters[1].Health < MatchState.KO_HEALTH;

		switch (match.phase) {
		case MatchState.PHASE_FIGHT:
			if (down0 || down1) match.Begin(MatchState.PHASE_KO, frame);
			break;

		case MatchState.PHASE_KO:
			if (!down0 && !down1) {
				// Healed back up (training regen) before the fade finished:
				// the KO is off, as it was with the old status bar.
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

	// Put both fighters back as the level spawned them. Replaces reloading
	// the map: no load hitch, and it is just another simulation frame.
	void StartRound(int frame) {
		roundStart[0].Restore(fighters[0]);
		roundStart[1].Restore(fighters[1]);
		match.Begin(MatchState.PHASE_FIGHT, frame + 1);
	}


	// ---- Cosmetics ---------------------------------------------------------

	void SpawnHitEffect(class<FighterHitEffect> cls, vector3 pos, BaseFighter source, BaseFighter victim) {
		if (currentFrame < presentedFrame) {
			// Replaying a frame that was already shown: keep the effect it
			// spawned last time instead of restarting its animation.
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
		// Keep effects any rewind can still reach (see RewindLimit). An effect
		// a replay can no longer find would be spawned again, once per replay.
		int rewindLimit = RewindLimit();
		for (int i = effects.Size() - 1; i >= 0; i--) {
			FighterHitEffect e = effects[i];
			if (!e) {
				effects.Delete(i);        // animation finished
			} else if (e.pendingReplay) {
				if (e.bornFrame < simFrame) {
					e.Destroy();          // the corrected timeline has no such hit
					effects.Delete(i);
				}
			} else if (e.bornFrame < rewindLimit) {
				effects.Delete(i);        // no rewind can reach it now
			}
		}
	}

	void TriggerShake(int intensity, int duration) {
		shakeStart = currentFrame;
		shakeEnd = currentFrame + duration;
		shakeIntensity = intensity;
	}

	// View offset for the current shake, if any. Uses a hash of the frame
	// rather than the RNG, which is synchronized playsim state.
	vector2 ShakeOffset() {
		if (shakeStart < 0 || simFrame >= shakeEnd) return (0, 0);
		return (shakeIntensity * Noise(simFrame * 2), shakeIntensity * Noise(simFrame * 2 + 1));
	}

	static double Noise(int n) {
		int h = n * 1103515245 + 12345;
		h = (h >> 16) & 0x7FFF;
		return h / 16383.5 - 1.0;
	}

	// ---- Queries (status bar) ---------------------------------------------

	clearscope int MatchPhase() const { return match.phase; }
	clearscope int RoundsWon(int p) const { return (p == 0 || p == 1) ? match.rounds[p] : 0; }
	clearscope int MatchWinner() const { return match.Winner(); }
	clearscope bool WantsRematch(int p) const { return (p == 0 || p == 1) && match.rematch[p]; }

	// The old status bar fade value at the frame being shown.
	clearscope double ScreenFade() const { return match.ScreenFade(simFrame); }

	clearscope int FramesAhead() const {
		return simFrame - confirmedFrame;
	}
}
