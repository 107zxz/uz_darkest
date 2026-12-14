extend class BaseFighter {
	const STAGE_HALF_WIDTH = 160;   // fighters stay within +/- this on X
	const MAX_SEPARATION = 160;     // furthest the fighters can be apart
	const PUSH_HALF_WIDTH = 6;      // half a fighter's width for push-apart
	const PUSH_HEIGHT = 40;         // push apart only when this close vertically

	void PhysicsTick() {
		if (otherP)
			UnstuckMe();
	}

	// Will be called every frame on BOTH players, so we should expect
	// the other player to do this too befor this gets called again
	// if we're inside each other
	void UnstuckMe() {
		float delta = Abs(otherP.Pos.X - Pos.X);

		float newX = Pos.X;

		// Keep in bounds
		newX = min(STAGE_HALF_WIDTH - PUSH_HALF_WIDTH, newX);
		newX = max(-STAGE_HALF_WIDTH + PUSH_HALF_WIDTH, newX);

		// Don't allow players to get too far apart!
		newX = max(otherP.Pos.X - MAX_SEPARATION, newX);
		newX = min(otherP.Pos.X + MAX_SEPARATION, newX);

		// Don't allow players to get too close together!
		if (Abs(Pos.Z - otherP.Pos.Z) < PUSH_HEIGHT && delta < PUSH_HALF_WIDTH * 2) {
			float seperation_force = PUSH_HALF_WIDTH * 2 - delta;

			newX -= seperation_force / 3 * Facing();
		}

		SetOrigin((newX,0,Pos.Z),true);
	}
}
