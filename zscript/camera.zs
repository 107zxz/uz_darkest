class Ancestor : PlayerPawn {

    BaseFighter allFighters[2];

    Default {
        Player.DisplayName "Spectator";
        +NOGRAVITY;
        +NOCLIP;
        Radius 8;
        Height 1;
    }
    
        
    // The fighters by player (pIdx), from BaseFighter.PairFighters. With only
    // one fighter on the map, both slots show it.
    void Setup(BaseFighter f0, BaseFighter f1) {
        allFighters[0] = f0 ? f0 : f1;
        allFighters[1] = f1 ? f1 : f0;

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

		// The one place the fighters are found and paired. Everything else
		// (camera, status bar, rollback session) takes them from here.
		BaseFighter f0, f1;
		BaseFighter.PairFighters(f0, f1);
		((Ancestor)(players[consoleplayer].mo)).Setup(f0, f1);
		session = RollbackSession.Create(f0, f1);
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
