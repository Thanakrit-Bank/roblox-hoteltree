local RS = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")

local NumberFormat = require(RS:WaitForChild("Modules"):WaitForChild("NumberFormat"))
local Remotes = RS:WaitForChild("Remotes")
local SyncData = Remotes:WaitForChild("SyncData")
local Notify = Remotes:WaitForChild("Notify")
local SyncQueueCount = Remotes:WaitForChild("SyncQueueCount")

local gui = script.Parent
local cashLabel = gui.CashPanel.Cash
local incLabel = gui.CashPanel.Income
local toast = gui.Toast
local queuePanel = gui:WaitForChild("QueuePanel")
local queueLabel = queuePanel:WaitForChild("Label")
local repPanel = gui:WaitForChild("ReputationPanel")
local repLabel = repPanel:WaitForChild("Label")
local guestPanel = gui:WaitForChild("GuestPanel")
local guestLabel = guestPanel:WaitForChild("Label")

SyncData.OnClientEvent:Connect(function(data)
    if data.Cash ~= nil then
        cashLabel.Text = "$" .. NumberFormat.Abbreviate(data.Cash)
    end
    if data.IncomePerSec ~= nil then
        incLabel.Text = "+$" .. NumberFormat.Abbreviate(data.IncomePerSec) .. "/s"
    end
    if data.Reputation ~= nil then
        repLabel.Text = "⭐ Reputation: " .. NumberFormat.Abbreviate(data.Reputation)
    end
    if data.GuestCount ~= nil then
        guestLabel.Text = "👥 Guests: " .. tostring(data.GuestCount)
    end
end)

SyncQueueCount.OnClientEvent:Connect(function(count)
    count = tonumber(count) or 0
    queueLabel.Text = string.format("⏳ Queue: %d", count)
    queuePanel.Visible = count > 0
end)

local toastQueue = {}
local showing = false
local function runToast()
    if showing then return end
    local msg = table.remove(toastQueue, 1)
    if not msg then return end
    showing = true
    toast.Text = msg
    TweenService:Create(toast, TweenInfo.new(0.3), {BackgroundTransparency = 0.1, TextTransparency = 0}):Play()
    task.delay(2.6, function()
        TweenService:Create(toast, TweenInfo.new(0.4), {BackgroundTransparency = 1, TextTransparency = 1}):Play()
        task.wait(0.5)
        showing = false
        runToast()
    end)
end

Notify.OnClientEvent:Connect(function(msg)
    table.insert(toastQueue, tostring(msg))
    runToast()
end)
