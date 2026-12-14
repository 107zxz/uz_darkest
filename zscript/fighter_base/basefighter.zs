class FighterStart : Actor {
	int pIdx;
}

class BaseFighter : Actor abstract {
	// Not saved: WorldLoaded attaches a fresh session after a load.
	transient RollbackSession session;

	StateLabel pendingCancelMove;
	State pendingCancelSourceState;
	int pendingCancelSourceTics;
	bool pendingCancelMoveValid;

	// Passed from SimPhysicsStep to SimStateStep within one frame. Recomputed
	// every frame, so rollback snapshots don't need them.
	bool landedThisFrame;
	bool frozenThisFrame;

	// Presentation data for the HUD, win screen and character select. Fixed
	// per class, so rollback snapshots never need them.
	meta String FighterName;    // shown as "<name> WINS"
	meta String Portrait;       // HUD face
	meta String WinSplash;      // match-over art
	meta String WinQuote;       // match-over line
	property FighterName: FighterName;
	property Portrait: Portrait;
	property WinSplash: WinSplash;
	property WinQuote: WinQuote;

	Default {
	// Only Abbey has art so far; the others fall back to hers.
	BaseFighter.FighterName "FIGHTER";
	BaseFighter.Portrait "textures/faces/AbbeyFace.resprite";
	BaseFighter.WinSplash "textures/ABBEYWIN.ase";
	BaseFighter.WinQuote "";

	Radius 12;
	Height 53;
	Scale 0.13;
	PainChance 255;
	PainSound "";
	Health 150;
// 	Health 18;
	
	Friction 0.8780;
	// Physics values are calibrated for 35-Hz tics; rescale for 60 Hz.
	Gravity 0.34027778;
	  
	+SHOOTABLE;
	+CASTSPRITESHADOW;
	+NOBLOOD;
	+BRIGHT;
	
	+BUDDHA;
	}
	
	// Setup that doesn't depend on the other fighter. Pairing (pIdx, otherP)
	// happens in PairFighters once the level is loaded.
	override void BeginPlay() {
		Super.BeginPlay();
		BuildMoveList();
	}
	
	// While a session is attached it advances this fighter (see SimTick) and
	// the world thinker tick does nothing, so gameplay never runs twice.
	override void Tick() {
		if (session) return;

		// No match simulation (e.g. a map without both fighters): sample this
		// player's controls directly and tick like an ordinary actor.
		int buttons = players[0].cmd.buttons;
		if (pIdx == 1)
			buttons = playeringame[1] ? players[1].cmd.buttons : MapLocalCoopInput(buttons);
		SetFrameInput(buttons);
		SimTick();
	}

	// A queued move cancel holds the source state for one tic. If another
	// action changed that state first, discard the request.
	bool HasPendingMoveCancel() {
		if (!pendingCancelMoveValid) return false;
		if (curstate == pendingCancelSourceState && tics == pendingCancelSourceTics)
			return true;

		pendingCancelMoveValid = false;
		pendingCancelSourceState = null;
		return false;
	}

	void ApplyPendingMoveCancel() {
		StateLabel nextMove = pendingCancelMove;
		pendingCancelMoveValid = false;
		pendingCancelSourceState = null;
		SetStateLabel(nextMove);
	}

	// Advance one simulation frame using the input set by SetFrameInput, for
	// a fighter ticking on its own. A match session runs the two phases for
	// both fighters in turn instead (see RollbackSession.RunFrame).
	void SimTick() {
		SimPhysicsStep();
		SimStateStep();
		FlushWhiffEffect();
	}

	// Phase 1: movement, gravity, landing detection and push-apart. This runs
	// for both fighters before either state machine, so whatever a state does
	// to a fighter (a grab carrying its victim, a throw dropping it to the
	// floor, hitstun knockback) has the last word on the frame instead of
	// being moved again by physics straight after.
	void SimPhysicsStep() {
		// Frames can run outside the world ticker (rollback speculation and
		// replays), where the engine doesn't reset interpolation for us.
		ClearInterpolation();

		bool wasAirborne = Pos.Z != FloorZ;
		frozenThisFrame = freezetics > 0;

		// Run the engine tick with the state countdown held, so it only moves
		// the actor (or uses up a freeze tic). SimStateStep advances the state.
		State heldState = curstate;
		int heldTics = tics;
		tics = -1;
		Super.Tick();
		if (curstate == heldState) tics = heldTics;

		// Only a fall that physics carried to the floor counts as landing. A
		// state that puts a fighter on the floor with SetOrigin (a throw
		// dropping its victim) is not a landing and must not cancel to LAND.
		landedThisFrame = wasAirborne && Pos.Z == FloorZ;

		PhysicsTick();
	}

	// Phase 2: animation state, input buffer and move logic.
	void SimStateStep() {
		// A queued move cancel holds its source frame for one tic, then takes
		// effect, even during hitstop.
		if (HasPendingMoveCancel())
			ApplyPendingMoveCancel();
		// A hit earlier in this phase may have just set freezetics. Hold the
		// state then too, so hitstop lasts the same whichever fighter ticks first.
		else if (!frozenThisFrame && freezetics <= 0)
			AdvanceState();

		InputTick();
		MovesTick();
	}

	// The state countdown from the engine's Actor.Tick, which SimPhysicsStep
	// holds while the engine moves the actor.
	void AdvanceState() {
		if (tics == -1) return;
		if (--tics <= 0) SetState(curstate.NextState);
	}
}

#include "zscript/fighter_base/basefighter_context.zs"
#include "zscript/fighter_base/basefighter_input.zs"
#include "zscript/fighter_base/basefighter_physics.zs"
#include "zscript/fighter_base/basefighter_moves.zs"
#include "zscript/fighter_base/basefighter_movelist.zs"
#include "zscript/fighter_base/basefighter_combo.zs"
#include "zscript/fighter_base/fighter_snapshot.zs"
