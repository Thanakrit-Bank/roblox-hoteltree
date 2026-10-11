-- แปลงตัวเลขเป็นข้อความอ่านง่าย
--  < 100   : ทศนิยม 1 ตำแหน่ง (ตัด .0 ทิ้ง)  เช่น 1.15 -> "1.2", 50 -> "50"
--  100-999 : จำนวนเต็ม                         เช่น 246 -> "246"
--  >= 1000 : suffix K/M/B/...                  เช่น 1500 -> "1.5K"
local NumberFormat = {}

local SUFFIXES = {"", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc"}

function NumberFormat.Abbreviate(n)
    n = n or 0
    if n < 100 then
        local s = string.format("%.1f", n)
        if s:sub(-2) == ".0" then   -- ตัด .0 ทิ้ง (1.0 -> "1")
            s = s:sub(1, -3)
        end
        return s
    elseif n < 1000 then
        return tostring(math.floor(n))
    end
    local idx = math.floor(math.log(n, 1000))
    idx = math.clamp(idx, 1, #SUFFIXES - 1)
    local scaled = n / (1000 ^ idx)
    local s = (string.format("%.2f", scaled):gsub("0+$", ""):gsub("%.$", ""))
    return s .. SUFFIXES[idx + 1]
end

return NumberFormat
