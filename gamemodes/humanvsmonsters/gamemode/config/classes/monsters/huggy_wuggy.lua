return {
    ID = "huggy_wuggy",
    Category = "monsters",
    Enabled = true,
    Order = 1,
    Name = "Хагги Ваги",
    Description = "Это высокое антропоморфное существо, покрытое густым ярко-синим мехом. У него непропорционально длинные руки и ноги, которые заканчиваются большими жёлтыми кистями и ступнями с ремнями-липучками на ладонях — именно ими он и «обнимает» жертв. Туловище округлое и небольшое, голова крупная, отдалённо напоминает сердце, с большими чёрными глазами и широкими красными мультяшными губами, образующими улыбку. На шее — синий бант.",
    Backend = "drgbase",
    Adapter = "generic",
    EntityClass = "npc_drg_huggy_wuggy",
    Model = "models/mentrillum/poppyplaytime/gmod_port/huggywuggy.mdl",
    Preview = { Sequence = "idle2", Yaw = 12 },
    Abilities = {
        { ID = "strike", Name = "Удар", Key = "ЛКМ", Description = "Атака в ближнем бою." },
    },
}
