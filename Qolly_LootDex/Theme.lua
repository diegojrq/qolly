local _, LD = ...
-- Original LootDex design tokens. No external media or runtime dependencies.
local T={
    colors={window={.035,.044,.055,1},panel={.055,.068,.082,1},row={.068,.082,.098,1},
        alternate={.078,.094,.111,1},hover={.105,.16,.19,1},selected={.075,.20,.24,1},
        divider={.13,.17,.20,1},accent={.24,.77,.80,1}},
    text={primary="e1e8ed",secondary="92a4b1",accent="64d2d5",muted="70838f"},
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
