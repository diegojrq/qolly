local _, LD = ...
function LD.CreateNearby(prefs, selectRow)
    local view = {}
    view.frame = LD.UI.window("Nearby · LootDex", 310, 328, prefs, "QollyLootDexNearby", {{8,-36,294,286}})
    LD.UI.text(view.frame, "GameFontHighlightSmall", 14, -43, 282):SetText("Somente nameplates observadas.\nNão representa todas as criaturas próximas.")
    view.list = LD.UI.list(view.frame, 282, 14, -82, 7, selectRow)
    function view.refresh(model) view.list.update(model.nearby()) end
    return view
end
