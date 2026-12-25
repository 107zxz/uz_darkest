class Ancestor : PlayerPawn {

    const BASE_FOV = 95.0;
    const BASE_VIEW_Z = 56.0;

    // Superflash: how the view looks from StartSuper() to EndSuperFlash()
    const SUPER_VIEW_Z = 28.0;      // above the active fighter's feet
    const SUPER_LIGHT = 0.3;        // sector light multiplier
    const SUPER_EASE_IN = 6;        // frames
    const SUPER_EASE_OUT = 8;       // frames

    BaseFighter allFighters[2];

    // The flash only reads the match state and is never rolled back, so it stays smooth
    double superFlash;              // 0 = normal view, 1 = full superflash
    double superFocus;              // 0 = first fighter, 1 = second
    vector2 superOffset;
    double superFov;
    Array<int> baseLight;           // every sector's own light level, while dimmed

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

        Player.FOV = BASE_FOV;
		Player.ViewZ = BASE_VIEW_Z;
    }

    void UpdateSuperFlash(RollbackSession session) {
        bool active = session && session.match.superFlash;
        int target = session ? session.match.superOwner : 0;
        // Slide to the new view if one fighter supers during the other's flash
        double step = 1.0 / SUPER_EASE_IN;
        superFocus = superFlash <= 0 ? target : clamp(double(target), superFocus - step, superFocus + step);
        if (session) {
            double follow = superFlash <= 0 ? 1.0 : 0.35;
            superOffset += (session.match.superOffset - superOffset) * follow;
            superFov += (session.match.superFov - superFov) * follow;
        }

        if (active) superFlash = min(1.0, superFlash + 1.0 / SUPER_EASE_IN);
        else superFlash = max(0.0, superFlash - 1.0 / SUPER_EASE_OUT);
    }

    void DimSectors(double amount) {
        if (amount <= 0) {
            for (int i = 0; i < baseLight.Size(); i++)
                level.Sectors[i].SetLightLevel(baseLight[i]);
            baseLight.Clear();
            return;
        }
        if (baseLight.Size() == 0)
            for (int i = 0; i < level.Sectors.Size(); i++)
                baseLight.Push(level.Sectors[i].lightlevel);
        double scale = 1.0 - (1.0 - SUPER_LIGHT) * amount;
        for (int i = 0; i < baseLight.Size(); i++)
            level.Sectors[i].SetLightLevel(int(baseLight[i] * scale));
    }
    
    override void PlayerThink() {
        if (allFighters[0] && allFighters[1]) {
            double viewX = (allFighters[0].Pos.X + allFighters[1].Pos.X) / 2;
            double avgZ = (allFighters[0].Pos.Z + allFighters[1].Pos.Z) / 2;
			
			
			viewX = clamp(viewX, -80, 80);
            double viewZ = avgZ/3.0 + BASE_VIEW_Z;
        
            vector2 shake = (0, 0);
            let session = AncestorReminderer.GetSession();
            if (session) shake = session.ShakeOffset();

            UpdateSuperFlash(session);
            double ease = superFlash * superFlash * (3 - 2 * superFlash);
            if (ease > 0) {
                vector3 focus = allFighters[0].Pos + (allFighters[1].Pos - allFighters[0].Pos) * superFocus;
                viewX += (focus.X + superOffset.X - viewX) * ease;
                viewZ += (focus.Z + SUPER_VIEW_Z + superOffset.Y - viewZ) * ease;
            }
            Player.FOV = BASE_FOV + (superFov - BASE_FOV) * ease;
            DimSectors(ease);

            SetViewPos((viewX - Pos.X + shake.X, 0, shake.Y), VPSF_ABSOLUTEOFFSET);
            Player.ViewZ = viewZ;
        }
    }
}

class AncestorReminderer : StaticEventHandler {
	
	RollbackSession session;

	override void WorldLoaded (WorldEvent e) {
		
		
		// The engine runs 35 tics per second; this makes it 60
		CVar.FindCVar('i_timescale').SetFloat(60.0 / 35.0);

		
		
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
