-- Server routing and limits. Local range uses Source units.
return {
    Enabled=true,
    LocalRadius=800,
    MaxCharacters=280,
    MessageCooldown=0.65,
    AnnouncementCooldown=5,
    TypingTimeout=5,
    HistoryLimit=100,
    CloseAfterSend=true, -- A successful submission closes the input frame.
    AnnouncementSound="buttons/button9.wav",
}
