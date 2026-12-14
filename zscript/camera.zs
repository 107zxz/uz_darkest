class Ancestor : PlayerPawn {

    BaseFighter allFighters[2];

    float playerDistance;

    Default {
        Player.DisplayName "Spectator";
        +NOGRAVITY;
        +NOCLIP;
        Radius 8;
        Height 1;
    }
    
        
    void Setup() {
        // Spawn in a fighter
        ThinkerIterator fighterFinder = ThinkerIterator.Create("BaseFighter");
        allFighters[0] = (BaseFighter)(fighterFinder.Next());
        allFighters[1] = (BaseFighter)(fighterFinder.Next());
        
        
        if (!allFighters[1]) allFighters[1] = allFighters[0];
        
        Player.FOV = 95;
		Player.ViewZ = 56.0;
    }
    
    override void PlayerThink() {
        if (allFighters[0] && allFighters[1]) {
            float avgX = (allFighters[0].Pos.X + allFighters[1].Pos.X) / 2;
            float avgZ = (allFighters[0].Pos.Z + allFighters[1].Pos.Z) / 2;
			
			// Clamp X between bounds
			avgX = Min(avgX, 80);
			avgX = Max(avgX, -80);
        
            // Move only the rendered viewpoint. The PlayerPawn's world position
            // participates in UZDoom's consistency checksum and must remain fixed.
            // Hit shake comes from the rollback session so it rewinds with the
            // hit. (Engine quakes spawned during speculation would be deleted.)
            vector2 shake = (0, 0);
            let session = AncestorReminderer.GetSession();
            if (session) shake = session.ShakeOffset();
            SetViewPos((avgX - Pos.X + shake.X, 0, shake.Y), VPSF_ABSOLUTEOFFSET);
            Player.ViewZ = avgZ/3.0 + 56.0;
            
            playerDistance = Abs(allFighters[0].Pos.X - allFighters[1].Pos.X);
			
// 			Player.FOV = max(ATan(playerDistance/2/-Pos.Y)*1.9,95);
        }
    }
}

class AncestorReminderer : StaticEventHandler {
	// Not saved (static handler); recreated on every level load.
	RollbackSession session;

	override void WorldLoaded (WorldEvent e) {
		// UZDoom's base tick is 35 Hz. A 0.583333 scale advances 60 game tics
		// per real second while keeping the engine's wall-clock pacing correct.
		CVar.FindCVar('i_timescale').SetFloat(1.5833333333);
		((Ancestor)(players[consoleplayer].mo)).Setup();
		((Ancestor)(players[consoleplayer].mo)).allFighters[0].PostBeginPlay();
		((Ancestor)(players[consoleplayer].mo)).allFighters[1].PostBeginPlay();

		session = RollbackSession.Create();
	}

	override void WorldUnloaded (WorldEvent e) {
		if (session) session.Detach();
		session = null;
	}

	override void WorldTick() {
		if (session) session.WorldTick();
	}

	// Modified-UZDoom hook; see RollbackSession.
	override void RollbackUpdate(int latestLocalTic, int latestConfirmedTic) {
		if (session) session.NetUpdate();
	}

	static clearscope RollbackSession GetSession() {
		let handler = AncestorReminderer(StaticEventHandler.Find('AncestorReminderer'));
		return handler ? handler.session : null;
	}
}
