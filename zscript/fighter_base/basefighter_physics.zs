extend class BaseFighter {
	const STAGE_HALF_WIDTH = 160;   
	const MAX_SEPARATION = 160;     
	const PUSH_HALF_WIDTH = 6;      
	const PUSH_HEIGHT = 40;         

	void PhysicsTick() {
		if (otherP)
			UnstuckMe();
	}

	
	
	
	void UnstuckMe() {
		float delta = Abs(otherP.Pos.X - Pos.X);

		float newX = Pos.X;

		
		newX = min(STAGE_HALF_WIDTH - PUSH_HALF_WIDTH, newX);
		newX = max(-STAGE_HALF_WIDTH + PUSH_HALF_WIDTH, newX);

		
		newX = max(otherP.Pos.X - MAX_SEPARATION, newX);
		newX = min(otherP.Pos.X + MAX_SEPARATION, newX);

		
		if (Abs(Pos.Z - otherP.Pos.Z) < PUSH_HEIGHT && delta < PUSH_HALF_WIDTH * 2) {
			float seperation_force = PUSH_HALF_WIDTH * 2 - delta;

			newX -= seperation_force / 3 * Facing();
		}

		SetOrigin((newX,0,Pos.Z),true);
	}
}
