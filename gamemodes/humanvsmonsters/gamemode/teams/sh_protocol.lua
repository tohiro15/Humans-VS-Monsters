-- Keep the wire format together. Order and bit widths must agree on both ends.
HVM.Teams.Messages = {
    OPEN = "HVM.TeamPicker.Open",
    UPDATE = "HVM.TeamPicker.Update",
    CHOOSE = "HVM.TeamPicker.Choose",
    REJECTED = "HVM.TeamPicker.Rejected",
    CHOSEN = "HVM.TeamPicker.Chosen",
    OPEN_REQUEST = "HVM.TeamPicker.OpenRequest",
    CLOSE_REQUEST = "HVM.TeamPicker.CloseRequest",
    CLOSED = "HVM.TeamPicker.Closed",
}

if SERVER then
    for _, name in pairs(HVM.Teams.Messages) do
        util.AddNetworkString(name)
    end

    function HVM.Teams.WritePickerState(state)
        net.WriteUInt(math.min(255, state.MonsterLimit), 8)
        net.WriteUInt(math.min(255, state.MonsterOccupied), 8)
        net.WriteBool(state.CanJoinMonsters == true)
    end
else
    function HVM.Teams.ReadPickerState(picker)
        picker.MonsterLimit = net.ReadUInt(8)
        picker.MonsterOccupied = net.ReadUInt(8)
        picker.CanJoinMonsters = net.ReadBool()
    end
end
