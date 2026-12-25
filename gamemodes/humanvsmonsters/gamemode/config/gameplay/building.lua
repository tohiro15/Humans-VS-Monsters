-- Builder slots. Durations are seconds; props become damageable once frozen.
return {
    Enabled=true,
    MaxProps=10,
    DefaultHealth=100,
    RecoverySeconds=30, -- Starting setting; tune without changing the implementation.
    SelfDamageCooldown=false,
    WorldDamageCooldown=false,
    DamageFlashSeconds=2.5,
    -- Optional exact model names (lowercase) override the default HP.
    HealthByModel={},
}
