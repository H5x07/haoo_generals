local U = require "packages.utility.utility"

local luoze = fk.CreateSkill {
  name = "huang__luoze",
}

local declared_mark = "huang__luoze-declared-turn"
local failed_mark = "huang__luoze-failed-turn"
local pick_player = "huang__luoze-pick-player"
local pick_pile = "huang__luoze-pick-pile"

Fk:loadTranslationTable {
  ["huang__luoze"] = "洛择",
  [":huang__luoze"] = "当你需要使用或打出牌时，你可声明一个本回合未声明过的牌名，然后选择一名其他角色或翻开牌堆顶的一张牌。若其手牌中有同名牌，或你翻开的牌与声明的牌名相同，你如手牌般使用或打出此牌；否则〖洛择〗于此回合失效。",
  ["#huang__luoze"] = "洛择：声明本回合未声明过的牌名，然后选择一名其他角色或翻开牌堆顶的一张牌",
  ["#huang__luoze-name"] = "洛择：声明本回合未声明过的一种牌名",
  ["#huang__luoze-choice"] = "洛择：选择一名其他角色，或翻开牌堆顶的一张牌",
  ["#huang__luoze-target"] = "洛择：选择一名其他角色，查找与声明牌名相同的手牌",
  ["#huang__luoze-pick"] = "洛择：选择一张同名牌",
  ["#huang__luoze-use"] = "洛择：使用这张牌",
  [pick_player] = "选择一名其他角色",
  [pick_pile] = "翻开牌堆顶一张牌",
}

local function matchesRequestName(card, pattern)
  -- Only constrain the name before seeing the physical card; check suit/rank later.
  return Exppattern:Parse(pattern):matchExp(card.trueName .. "|.|.|.|" .. card.name)
end

local function availableNames(player, pattern, responding, extra)
  local used = player:getTableMark(declared_mark)
  return table.filter(Fk:getAllCardNames("btde"), function(name)
    if table.contains(used, name) then return false end
    local card = Fk:cloneCard(name)
    if pattern and not matchesRequestName(card, pattern) then return false end
    if responding then return not player:prohibitResponse(card) end
    if pattern and card.is_passive then
      return not (extra and extra.not_passive) and not player:prohibitUse(card)
    end
    return #card:getAvailableTargets(player, extra) > 0
  end)
end

local function enabled(player)
  return not player.dead and player:getMark(failed_mark) == 0
end

luoze:addEffect("viewas", {
  pattern = ".",
  anim_type = "control",
  prompt = "#huang__luoze",
  filter_pattern = { min_num = 0, max_num = 0, pattern = "" },
  card_filter = Util.FalseFunc,
  view_as = Util.DummyFunc,
  feasible = Util.TrueFunc,
  enabled_at_play = function(self, player)
    return enabled(player) and #availableNames(player) > 0
  end,
  enabled_at_response = function(self, player, responding)
    if not enabled(player) then return false end
    local handler = ClientInstance and ClientInstance.current_request_handler
    return #availableNames(player, Fk.currentResponsePattern, responding, handler and handler.extra_data) > 0
  end,
  enabled_at_nullification = function(self, player)
    return enabled(player) and #availableNames(player, "nullification", false) > 0
  end,
  on_use = function(self, room, use, _, params)
    local player = use.from
    if not enabled(player) or not self:isEffectable(player) then return luoze.name end

    local pattern = params and params.pattern
    local responding = params and params.is_response
    local extra = params and params.extra_data or {}
    local names = availableNames(player, pattern, responding, extra)
    if #names == 0 then return luoze.name end
    local declared = U.askForChooseCardNames(room, player, names, 1, 1, luoze.name,
      "#huang__luoze-name", nil, true)[1]
    if not declared or not table.contains(names, declared) then return luoze.name end
    room:addTableMarkIfNeed(player, declared_mark, declared)
    room:sendLog { type = "#Choice", from = player.id, arg = declared, toast = true }

    local others = room:getOtherPlayers(player, false)
    local choices = #others > 0 and { pick_player, pick_pile } or { pick_pile }
    local choice = room:askToChoice(player, {
      choices = choices, skill_name = luoze.name, prompt = "#huang__luoze-choice", cancelable = false,
    })
    local found, target, top = {}, nil, nil
    if choice == pick_player and #others > 0 then
      target = room:askToChoosePlayers(player, {
        targets = others, min_num = 1, max_num = 1, cancelable = false,
        skill_name = luoze.name, prompt = "#huang__luoze-target",
      })[1]
      if target and not target.dead then
        found = table.filter(target:getCardIds("h"), function(id)
          return Fk:getCardById(id).name == declared
        end)
      end
    elseif choice == pick_pile then
      local ids = room:getNCards(1)
      top = ids[1]
      if top then
        room:turnOverCardsFromDrawPile(player, ids, luoze.name)
        room:returnCardsToDrawPile(player, ids, luoze.name)
        if room:getCardArea(top) == Card.DrawPile and Fk:getCardById(top).name == declared then
          found = { top }
        end
      end
    else
      return luoze.name
    end

    if #found == 0 then
      room:setPlayerMark(player, failed_mark, 1)
      room:invalidateSkill(player, luoze.name, "-turn")
      return luoze.name
    end

    local usable = table.filter(found, function(id)
      local card = Fk:getCardById(id)
      if pattern and not card:matchPattern(pattern) then return false end
      if responding then return not player:prohibitResponse(card) end
      if pattern and card.is_passive then
        return not extra.not_passive and not player:prohibitUse(card)
      end
      return #card:getAvailableTargets(player, extra) > 0
    end)
    if #usable == 0 or player.dead then return luoze.name end

    local id = usable[1]
    if target and #usable > 1 then
      id = room:askToChooseCard(player, {
        target = target, flag = { card_data = { { "$Hand", usable } } },
        skill_name = luoze.name, prompt = "#huang__luoze-pick",
      })
    end
    if not table.contains(usable, id) then return luoze.name end
    local card = Fk:getCardById(id)
    if responding or (pattern and card.is_passive) then
      return { from = player, tos = {}, card = card }
    end

    -- Let the native real-card selector handle fixed and multi-stage targets.
    local extra_use = table.simpleClone(extra)
    if extra_use.bypass_times == nil then extra_use.bypass_times = false end
    if extra_use.extraUse == nil then extra_use.extraUse = false end
    extra_use.expand_pile = { id }
    return room:askToUseRealCard(player, {
      pattern = { id }, expand_pile = { id }, extra_data = extra_use,
      skill_name = luoze.name, prompt = "#huang__luoze-use", cancelable = false, skip = true,
    }) or luoze.name
  end,
})

return luoze
