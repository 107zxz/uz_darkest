class FighterStart : Actor {
	int pIdx;
}

class BaseFighter : Actor abstract {
	transient RollbackSession session;

	StateLabel pendingCancelMove;
	State pendingCancelSourceState;
	int pendingCancelSourceTics;
	bool pendingCancelMoveValid;

	bool landedThisFrame;
	bool frozenThisFrame;
	
	meta String FighterName;    
	meta String Portrait;       
	meta String WinSplash;      
	meta String WinQuote;       
	property FighterName: FighterName;
	property Portrait: Portrait;
	property WinSplash: WinSplash;
	property WinQuote: WinQuote;
	
	double superMeter;
	property superMeter: superMeter;
	
	Array<ProjectileState> ownedProjectiles;

	Default {
	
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
	BaseFighter.superMeter 0;

	
	Friction 0.8780;
	
	Gravity 0.34027778;
	  
	+SHOOTABLE;
	+CASTSPRITESHADOW;
	+NOBLOOD;
	+BRIGHT;
	
	+BUDDHA;
	}
	
	
	
	override void BeginPlay() {
		Super.BeginPlay();
		BuildMoveList();
	}
	
	
	
	override void Tick() {
		if (session) return;
	
		int buttons = players[0].cmd.buttons;
		if (pIdx == 1)
			buttons = playeringame[1] ? players[1].cmd.buttons : MapLocalCoopInput(buttons);
		SetFrameInput(buttons);
		SimTick();
	}

	
	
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

	void SimTick() {
		SimPhysicsStep();
		SimStateStep();
	}

	void SimPhysicsStep() {
		ClearInterpolation();

		bool wasAirborne = Pos.Z != FloorZ;
		frozenThisFrame = freezetics > 0;
		
		State heldState = curstate;
		int heldTics = tics;
		tics = -1;
		Super.Tick();
		if (curstate == heldState) tics = heldTics;
	
		landedThisFrame = wasAirborne && Pos.Z == FloorZ;

		PhysicsTick();
	}

	
	void SimStateStep() {
		
		
		if (HasPendingMoveCancel())
			ApplyPendingMoveCancel();
		
		
		else if (!frozenThisFrame && freezetics <= 0)
			AdvanceState();

		InputTick();
		MovesTick();
	}

	
	void AdvanceState() {
		// Tic projectiles
		for (int i = 0; i < ownedProjectiles.Size(); i++) {
			if (!ownedProjectiles[i]) continue;

			if (--ownedProjectiles[i].projectiletics <= 0) {
				ownedProjectiles[i].p.SetState(ownedProjectiles[i].p.CurState.NextState);
        		ownedProjectiles[i].projectileTics = ownedProjectiles[i].p.curstate.Tics;
			}
		}

		if (tics == -1) return;
		if (--tics <= 0) {
			SetState(curstate.NextState);
		}
	}
}

#include "zscript/fighter_base/basefighter_context.zs"
#include "zscript/fighter_base/basefighter_input.zs"
#include "zscript/fighter_base/basefighter_physics.zs"
#include "zscript/fighter_base/basefighter_moves.zs"
#include "zscript/fighter_base/basefighter_movelist.zs"
#include "zscript/fighter_base/basefighter_combo.zs"
#include "zscript/fighter_base/basefighter_snapshot.zs"
#include "zscript/fighter_base/basefighter_projectile.zs"
