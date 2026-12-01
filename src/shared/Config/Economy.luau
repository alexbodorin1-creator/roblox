--!strict

-- Валюта игрока (Col). Хранится в профиле (поле Gold) и сохраняется в DataStore.

local Economy = {}

Economy.CurrencyName = "Col"
Economy.StartingMoney = 250 -- для новых профилей
Economy.MaxMoney = 999_999_999

-- Атрибут на Player с текущим балансом (реплицируется, дублирует ремоут MoneyChanged).
Economy.Attribute = "Money"

return Economy
