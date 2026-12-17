class ProjectileState play {
    State projectileState;
    vector3 position;
    vector3 velocity;
    int projectileTics;
    int freezeTics;


    void capture(BaseProjectile p) {
        projectileState = p.curstate;
        position = p.pos;
        velocity = p.vel;
        projectileTics = p.tics;
        freezeTics = p.freezetics;
    }
    
    void restore(BaseProjectile p) {
        p.setState(projectileState, true);
        p.SetOrigin(position, true);
        p.vel = velocity;
        p.tics = projectileTics;
        p.freezetics = freezeTics;
    }
}

class BaseProjectile : Actor abstract {
    ProjectileState projectileState;

    void setup() {
        Tick();
        projectileState = New('ProjectileState');
        projectileState.capture(self);
    }
}