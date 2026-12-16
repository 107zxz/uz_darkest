class Ancestor : PlayerPawn {

    BaseFighter allFighters[2];

    Default {
        Player.DisplayName "Spectator";
        +NOGRAVITY;
        +NOCLIP;
        Radius 8;
        Height 1;
    }
    
        
    
    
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
			
			
			avgX = Min(avgX, 80);
			avgX = Max(avgX, -80);
        
            
            
            
            
            vector2 shake = (0, 0);
            let session = AncestorReminderer.GetSession();
            if (session) shake = session.ShakeOffset();
            SetViewPos((avgX - Pos.X + shake.X, 0, shake.Y), VPSF_ABSOLUTEOFFSET);
            Player.ViewZ = avgZ/3.0 + 56.0;
        }
    }
}

class AncestorReminderer : StaticEventHandler {
	
	RollbackSession session;

	override void WorldLoaded (WorldEvent e) {
		
		
		CVar.FindCVar('i_timescale').SetFloat(1.5833333333);

		
		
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

	
	override void RollbackUpdate(int latestLocalTic, int latestConfirmedTic) {
		if (session) session.NetUpdate();
	}

	static clearscope RollbackSession GetSession() {
		let handler = AncestorReminderer(StaticEventHandler.Find('AncestorReminderer'));
		return handler ? handler.session : null;
	}
}
