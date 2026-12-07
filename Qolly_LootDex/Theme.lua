local _, LD = ...
-- Design tokens. Qolly: cores do Qolly (dourado do jogo sobre a moldura escura) no lugar
-- do azul-petróleo original do LootDex.
local T={
    colors={window={.05,.05,.05,.92},panel={0,0,0,.25},row={1,1,1,.04},
        alternate={1,1,1,.07},hover={1,.82,0,.16},selected={1,.82,0,.28},
        divider={1,.82,0,.25},accent={1,.82,0,1},popup={.07,.07,.07,.98}},
    text={primary="ffffff",secondary="c8c8c8",accent="ffd100",muted="8c8c8c"},
    fonts={title="GameFontNormalLarge",body="GameFontHighlight",small="GameFontHighlightSmall"},
    quality={[0]="9d9d9d",[1]="e1e8ed",[2]="1eff00",[3]="559dff",[4]="be79ff",[5]="ff9b38",[6]="e6cc80"},
    layout={width=960,height=620,left=16,sidebar=272,content=316,contentWidth=602,
        bottom=558,row=36,icon=26,gap=4,padding=8,tabY=144,bodyTop=188,filterTop=270,advancedTop=330},
    columns={nameX=42,nameWidth=402,quantityX=454,quantityWidth=54,rateX=520,rateWidth=72,height=28},
}
function T.qualityRGB(quality)
    local hex=T.quality[quality] or T.text.muted
    return tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255
end
function T.ink(value,color) return "|cff"..(T.text[color] or color or T.text.primary)..tostring(value).."|r" end
function T.paint(texture,key) texture:SetColorTexture(unpack(T.colors[key])) end
LD.Theme=T
