// Hit sparks. Client-side: purely visual, never part of the synchronized
// world, and unaffected by the engine's own prediction cleanup. That lets the
// rollback session spawn them from speculative frames and remove or keep
// them when it replays.
class FighterHitEffect : Actor abstract {
	int bornFrame;       // simulation frame that spawned this
	int ownerIdx;        // pIdx of the fighter whose hit spawned it
	bool pendingReplay;  // rewound; removed unless the replay spawns it again

	Default {
		+CLIENTSIDE;
	}

	virtual double HitEffectVerticalOffset() { return -32; }

	void PlaceHitEffect(vector3 basePos, BaseFighter source, BaseFighter victim) {
		if (source == null) return;
		bXFLIP = source.bXFLIP;
		int offsetMult = bXFLIP ? -1 : 1;
		double effectZ = (victim ? victim.Pos.Z + victim.Height * 0.5 : basePos.Z) + HitEffectVerticalOffset();
		SetOrigin((basePos.X + 8 * offsetMult, basePos.Y, effectZ), false);
	}

	void InitializeHitEffect(BaseFighter source, BaseFighter victim) {
		PlaceHitEffect(Pos, source, victim);
		SetStateLabel('Visible');
	}
}

class SmashPuff : FighterHitEffect {

	Default {
		Scale 0.25;
		+NOGRAVITY;
		+BRIGHT;
		+NOINTERACTION;
		Height 1;
	}

	States {
	Spawn:
		TNT1 A 0;
	Visible:
		SPUF ABCDEFGH 2;
		Stop;
	}
}

class BlockPuff : FighterHitEffect {

	Default {
		Scale 0.1;
		+NOGRAVITY;
		+BRIGHT;
		+NOINTERACTION;
		Height 1;
	}

	States {
	Spawn:
		TNT1 A 0;
	Visible:
		SPUB ABCDEFGH 2;
		Stop;
	}
}

class SlashPuff : FighterHitEffect {
	override double HitEffectVerticalOffset() { return -96; }

	Default {
		Scale 0.37;
		+NOGRAVITY;
		+BRIGHT;
		+NOINTERACTION;
		Height 1;
	}

	States {
	Spawn:
                TNT1 A 0;
	Visible:
		SPUV ABCDEFGH 2;
		Stop;
	}
}

class ThisIsYou : Actor {
	Default {
		Scale 0.1;
// 		RenderStyle 'Add';
		+NOGRAVITY;
		+BRIGHT;
		+NOINTERACTION;
		Height 1;
	}
	
	States {
	Spawn:
		YOUU A 26;
		YOUU AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA 2 {
			Vel.Z += 0.15 * 0.34027778;
		}
		Stop;
	}
}