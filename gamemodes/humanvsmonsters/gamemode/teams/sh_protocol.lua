-- Keep the wire format together. Order and bit widths must agree on both ends.
-- OPEN starts with a server-generated class-path manifest string. The client
-- reads/registers it before camera fields and picker state.
-- CHOOSE request: assigned nonce UInt32, class string (<=32), count UInt3 (<=3),
-- count option-ID strings (each <=32). Missing choices use class defaults.
HVM.Teams.Messages = {
    OPEN = "HVM.TeamPicker.Open",
    UPDATE = "HVM.TeamPicker.Update",
    CHOOSE = "HVM.TeamPicker.Choose",
    REJECTED = "HVM.TeamPicker.Rejected",
    CHOSEN = "HVM.TeamPicker.Chosen",
    OPEN_REQUEST = "HVM.TeamPicker.OpenRequest",
    CLOSE_REQUEST = "HVM.TeamPicker.CloseRequest",
    CLOSED = "HVM.TeamPicker.Closed",
    READY = "HVM.TeamPicker.Ready",
    DECLINE = "HVM.TeamPicker.Decline",
    ASSIGN_ACCEPTED = "HVM.TeamPicker.AssignmentAccepted",
}

if SERVER then
    for _, name in pairs(HVM.Teams.Messages) do
        util.AddNetworkString(name)
    end

    function HVM.Teams.WritePickerState(state,side,nonce,deadline,ready)
        net.WriteUInt(math.min(255, state.MonsterLimit), 8)
        net.WriteUInt(math.min(255, state.MonsterOccupied), 8)
        net.WriteBool(state.CanJoinMonsters == true)
        net.WriteUInt(side or HVM.Constants.Team.HUMANS,8)
        net.WriteUInt(nonce or 0,32)
        net.WriteFloat(deadline or 0)
        net.WriteBool(ready==true)
    end
else
    function HVM.Teams.ReadPickerState(picker)
        picker.MonsterLimit = net.ReadUInt(8)
        picker.MonsterOccupied = net.ReadUInt(8)
        picker.CanJoinMonsters = net.ReadBool()
        picker.AllowedSide=net.ReadUInt(8)
        picker.Nonce=net.ReadUInt(32)
        picker.SelectionEnds=net.ReadFloat()
        picker.SelectionReady=net.ReadBool()
    end
end
