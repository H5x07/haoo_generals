local youpan = fk.CreateSkill { name = "ts__youpan" }
local records_mark = "ts__youpan_swaps"
local card_data_mark = "ts__youpan_swap_data"
local card_desc_mark = "@ts__youpan_card"

Fk:loadTranslationTable {
  ["ts__youpan"] = "幽蟠",
  [":ts__youpan"] = "出牌阶段，你可将一张装备牌置入一名角色的装备栏，选择其一项技能与装备技能互换直至该装备进入弃牌堆。",
  ["#ts__youpan"] = "幽蟠：选择一张装备牌与一名角色",
  ["#ts__youpan-skill"] = "幽蟠：选择 %dest 的一个技能与装备技能互换",
  ["@ts__youpan_card"] = "幽蟠",
}

local function records(room)
  return room:getBanner(records_mark) or {}
end

local function character_source(swaps, player, name)
  return table.find(swaps, function(rec)
    return rec.owner == player.id and rec.original == name and not table.find(swaps, function(nextSwap)
      return nextSwap.parent ~= nil and nextSwap.parent == rec.id
    end)
  end)
end

-- The official attached_equip flag describes the native source, not the
-- current source of a skill moved to a character by Youpan.
local native_is_equipment = Skill.isEquipmentSkill
Skill.isEquipmentSkill = function(self, player)
  local room = player and Fk:currentRoom()
  if room and character_source(records(room), player, self:getSkeleton().name) then return false end
  return native_is_equipment(self, player)
end

local function skill_candidates(player)
  local swaps = records(Fk:currentRoom())
  local choices = table.filter(player:getSkillNameList(), function(name)
    return not Fk.skills[name]:isEquipmentSkill(player)
  end)
  for _, rec in ipairs(swaps) do
    if rec.original and character_source(swaps, player, rec.original)
      and player:hasSkill(rec.original, true) then
      table.insertIfNeed(choices, rec.original)
    end
  end
  return choices
end

local function is_fixed_ride_effect(card, skill)
  local horse = card.sub_type == Card.SubtypeDefensiveRide or card.sub_type == Card.SubtypeOffensiveRide
  if not horse then return false end
  local specs = skill:getSkeleton().effect_spec_list
  return #specs > 0 and table.every(specs, function(spec) return spec[1] == "distance" end)
end

-- Install instance resolvers after all packages/cards are loaded. Both the card
-- type prototypes (used for virtual/printed cards) and physical card objects
-- (looked up by id in the client) need the same behavior.
local card_bases = {}
local function install_card_resolver(card, base)
  card.dynamicEquipSkills = function(self, player)
    local data = self:getMark(card_data_mark)
    if type(data) == "table" and data.skill then
      local result = {}
      for _, name in ipairs(data.keep or {}) do
        if Fk.skills[name] then table.insert(result, Fk.skills[name]) end
      end
      if Fk.skills[data.skill] then table.insert(result, Fk.skills[data.skill]) end
      return result
    end
    if base.dynamic_skills then return base.dynamic_skills(self, player) end
    if base.skills then return base.skills end
    if base.skill then return { base.skill } end
    return nil
  end

  card.dynamicDesc = function(self, player, lang)
    local data = self:getMark(card_data_mark)
    if type(data) == "table" and data.skill then
      local desc = Fk:translate(":" .. self.name, lang)
      local labels = {
        [Card.SubtypeWeapon] = "武器技能",
        [Card.SubtypeArmor] = "防具技能",
        [Card.SubtypeDefensiveRide] = "坐骑技能",
        [Card.SubtypeOffensiveRide] = "坐骑技能",
        [Card.SubtypeTreasure] = "宝物技能",
      }
      local label = labels[self.sub_type] or "装备技能"
      local skill_desc = require("packages.haoo_generals.youpan_client").equipmentSkillDescription(Fk.skills[data.skill], player, lang)
      if skill_desc == ":" .. data.skill then skill_desc = Fk:translate(data.skill, lang) end

      -- Cards without a replaceable native skill keep their complete original
      -- text (notably mounts' distance rule) and append the borrowed skill.
      if not data.original then
        return desc .. "<br /><b>幽蟠交换技能</b>：" .. skill_desc
      end

      local prefix = desc
      for _, old_label in ipairs({ "武器技能", "防具技能", "坐骑技能", "宝物技能", "装备技能" }) do
        local start = desc:find("<br%s*/?><b>" .. old_label .. "</b>：")
        if start then
          prefix = desc:sub(1, start - 1)
          break
        end
      end
      return prefix .. "<br /><b>" .. label .. "</b>：" .. skill_desc
    end
    if base.dynamic_desc then return base.dynamic_desc(self, player, lang) end
    return nil
  end
end

Fk:addPostLoadFunc(function()
  for _, prototype in pairs(Fk.all_card_types) do
    if prototype.type == Card.TypeEquip then
      local base = {
        dynamic_skills = prototype.dynamicEquipSkills,
        skills = prototype.equip_skills,
        skill = prototype.equip_skill,
        dynamic_desc = prototype.dynamicDesc,
      }
      card_bases[prototype.name] = base
      install_card_resolver(prototype, base)
    end
  end
  for _, card in ipairs(Fk.cards) do
    if card.type == Card.TypeEquip then
      local base = card_bases[card.name]
      if base then install_card_resolver(card, base) end
    end
  end
end)

youpan:addEffect("filter", {
  global = true,
  equip_skill_filter = function(self, skill, player)
    local name = skill:getSkeleton().name
    return table.find(records(Fk:currentRoom()), function(rec)
      return rec.wearer == player.id and rec.skill == name
    end) ~= nil
  end,
})

local function set_skill(room, player, name, acquire)
  if not player or not name then return end
  if acquire then
    if not player:hasSkill(name, true, true) then
      room:handleAddLoseSkills(player, name, nil, false, true)
    end
  elseif player:hasSkill(name, true, true) then
    room:handleAddLoseSkills(player, "-" .. name, nil, false, true)
  end
end

local function finish_swap(room, rec, previous, remaining)
  local owner = room:getPlayerById(rec.owner)
  if not owner then return end
  if rec.original and not table.find(previous, function(other) return other.parent == rec.id end)
    and not character_source(remaining, owner, rec.original) then
    set_skill(room, owner, rec.original, false)
  end
  -- A re-exchanged skill returns to the character only if its source swap is still active.
  if not rec.parent or table.find(remaining, function(other) return other.id == rec.parent end) then
    set_skill(room, owner, rec.skill, true)
  end
end

youpan:addEffect(fk.AfterCardsMove, {
  global = true,
  can_refresh = function(self, event, target, player, data)
    return #records(player.room) > 0 and player == player.room.alive_players[1]
  end,
  on_refresh = function(self, event, target, player, data)
    local room = player.room
    local current = table.simpleClone(records(room))
    local moved, discarded = {}, {}
    for _, move in ipairs(data) do
      for _, info in ipairs(move.moveInfo) do
        moved[info.cardId] = true
        if move.toArea == Card.DiscardPile then discarded[info.cardId] = true end
      end
    end

    local remaining, changed = {}, false
    for _, rec in ipairs(current) do
      if moved[rec.id] then
        changed = true
        rec = table.simpleClone(rec)
        if discarded[rec.id] then
          -- Finish only after publishing the surviving links.
          room:setCardMark(Fk:getCardById(rec.id), card_data_mark, 0)
          room:setCardMark(Fk:getCardById(rec.id), card_desc_mark, 0)
        else
          rec.wearer = room:getCardArea(rec.id) == Card.PlayerEquip and room:getCardOwner(rec.id).id or 0
        end
      end
      if not discarded[rec.id] then table.insert(remaining, rec) end
    end
    if changed then
      room:setBanner(records_mark, remaining)
      for _, rec in ipairs(current) do
        if discarded[rec.id] then finish_swap(room, rec, current, remaining) end
      end
    end
  end,
})

local function native_equip_skills(card, player)
  local result = {}
  local base = card_bases[card.name]
  if not base then return result end
  if base.dynamic_skills then
    local found = base.dynamic_skills(card, player)
    if found and #found > 0 then return found end
  end
  if base.skills then return base.skills end
  if base.skill then return { base.skill } end
  return result
end

youpan:addEffect("active", {
  anim_type = "control",
  prompt = "#ts__youpan",
  card_num = 1,
  target_num = 1,
  card_filter = function(self, player, id, selected)
    if #selected > 0 or not table.contains(player:getCardIds("he"), id) then return false end
    local card = Fk:getCardById(id)
    return card.type == Card.TypeEquip and not table.find(records(Fk:currentRoom()), function(rec) return rec.id == id end)
  end,
  target_filter = function(self, player, to, selected, cards)
    return #selected == 0 and #cards == 1 and to:canMoveCardIntoEquip(cards[1], true)
      and #skill_candidates(to) > 0
  end,
  on_use = function(self, room, effect)
    local target, id = effect.tos[1], effect.cards[1]
    if not target or not id or not target:canMoveCardIntoEquip(id, true) then return end
    local card = Fk:getCardById(id)
    room:moveCardIntoEquip(target, id, youpan.name, true, effect.from)
    if room:getCardArea(id) ~= Card.PlayerEquip or room:getCardOwner(id) ~= target then return end

    local choices = skill_candidates(target)
    if #choices == 0 then return end
    local chosen = room:askToChoice(effect.from, {
      choices = choices, skill_name = youpan.name,
      prompt = "#ts__youpan-skill::" .. target.id, cancelable = false,
    })
    if not table.contains(choices, chosen) then return end

    local native = native_equip_skills(card, target)
    local exchange = table.find(native, function(skill) return not is_fixed_ride_effect(card, skill) end)
    local kept = {}
    for _, skill in ipairs(native) do
      if skill ~= exchange then table.insertIfNeed(kept, skill:getSkeleton().name) end
    end
    local original = exchange and exchange:getSkeleton().name or nil

    local parent = character_source(records(room), target, chosen)
    set_skill(room, target, chosen, false)
    local payload = { skill = chosen, original = original, keep = kept }
    room:setCardMark(card, card_data_mark, payload)
    room:setCardMark(card, card_desc_mark, Fk:translate(chosen))

    -- The card has already entered the equip zone, so the engine did not call
    -- onInstall again after changing its dynamic skill list. Synchronize now.
    set_skill(room, target, chosen, true)
    if original then set_skill(room, target, original, true) end

    local list = table.simpleClone(records(room))
    table.insert(list, {
      id = id, owner = target.id, wearer = target.id,
      skill = chosen, original = original, parent = parent and parent.id,
    })
    room:setBanner(records_mark, list)
  end,
})

youpan:addTest(function(room, me)
  local target, nextOwner = room.players[2], room.players[3]
  FkTest.RunAddSkills(target, "rende|wusheng")
  FkTest.RunAddSkills(me, "rende")
  FkTest.runInRoom(function()
    local sword = table.find(Fk.cards, function(card) return card.name == "qinggang_sword" end)
    lu.assertIsTrue(sword ~= nil)
    room:obtainCard(me, sword)
    local active = table.find(youpan.effect_spec_list, function(e) return e[1] == "active" end)[3]
    lu.assertEquals(active.max_phase_use_time, nil)
    lu.assertTrue(active.target_filter(nil, me, target, {}, { sword.id }))
    lu.assertTrue(active.target_filter(nil, me, me, {}, { sword.id })) -- 可选择自己
    active.on_use(nil, room, { from = me, tos = { target }, cards = { sword.id } })

    local rec = records(room)[1]
    local selected = rec.skill
    lu.assertTrue(table.contains({ "rende", "wusheng" }, selected))
    lu.assertEquals(table.contains(skill_candidates(target), "wusheng"), selected ~= "wusheng")
    local client = require("packages.haoo_generals.youpan_client")
    local visible = client.transform({
      { orig_name = selected, name = Fk:translate(selected), description = "selected" },
    }, target.id, target, { rec })
    lu.assertFalse(table.find(visible, function(entry) return entry.orig_name == selected end) ~= nil)
    local restored = table.find(visible, function(entry) return entry.orig_name == rec.original end)
    lu.assertIsTrue(restored ~= nil)
    lu.assertEquals(restored.description, client.equipmentSkillDescription(Fk.skills[rec.original], target))
    lu.assertFalse(string.find(restored.description, ":#", 1, true) ~= nil)
    local sampleEquipmentSkills = {
      { "#ice_sword_skill", "防止此伤害" },
      { "#axe_skill", "继续造成伤害" },
      { "#kylin_bow_skill", "坐骑牌" },
      { "#eight_diagram_skill", "进行判定" },
      { "#hualiu_skill", "距离+1" },
    }
    for _, sample in ipairs(sampleEquipmentSkills) do
      local skill = Fk.skills[sample[1]]
      lu.assertIsTrue(skill ~= nil)
      local description = client.equipmentSkillDescription(skill, target)
      lu.assertFalse(string.find(description, ":#", 1, true) ~= nil)
      lu.assertTrue(string.find(description, sample[2], 1, true) ~= nil)
    end
    local checkedEquipmentSkills = 0
    for name, skill in pairs(Fk.skills) do
      local attached = skill:getSkeleton().attached_equip
      local card = attached and Fk.all_card_types[attached]
      if card and card.package and (card.package.name == "standard_cards" or card.package.name == "maneuvering")
        and skill.name == "#" .. attached .. "_skill" then
        local description = client.equipmentSkillDescription(skill, target)
        lu.assertFalse(string.find(description, ":#", 1, true) ~= nil, name)
        lu.assertFalse(description == ":" .. name, name)
        checkedEquipmentSkills = checkedEquipmentSkills + 1
      end
    end
    lu.assertTrue(checkedEquipmentSkills >= 20)
    local desc = sword:getDynamicDescription(target)
    lu.assertTrue(string.find(desc, Fk:translate(":" .. selected), 1, true) ~= nil)
    local equipped = sword:getEquipSkills(target)
    lu.assertTrue(table.find(equipped, function(skill) return skill:getSkeleton().name == selected end) ~= nil)
    lu.assertFalse(table.find(equipped, function(skill) return skill:getSkeleton().name == "#qinggang_sword_skill" end) ~= nil)
    lu.assertTrue(target:hasSkill("#qinggang_sword_skill"))
    lu.assertEquals(target:getAttackRange(), 2)

    room:handleAddLoseSkills(target, "ts__jiba")
    lu.assertTrue(Fk.skills[selected]:isEquipmentSkill(target))
    lu.assertTrue(target:hasSkill(selected)) -- 技霸不使装备技能失效
    lu.assertFalse(target:hasSkill(rec.original)) -- 已换到角色方
    lu.assertFalse(Fk.skills[rec.original]:isEquipmentSkill(target))
    local other_general_skill = selected == "rende" and "wusheng" or "rende"
    lu.assertFalse(target:hasSkill(other_general_skill)) -- 普通角色技能仍失效
    room:handleAddLoseSkills(target, "-ts__jiba")
    lu.assertTrue(target:hasSkill(selected))
    lu.assertTrue(target:hasSkill(other_general_skill))
    room:obtainCard(nextOwner, sword)
    lu.assertFalse(target:hasSkill(selected))
    room:moveCardIntoEquip(nextOwner, sword, youpan.name, true, me)
    lu.assertTrue(nextOwner:hasSkill(selected))
    lu.assertFalse(nextOwner:hasSkill("#qinggang_sword_skill"))
    lu.assertEquals(nextOwner:getAttackRange(), 2)

    room:throwCard(sword, youpan.name, nextOwner, nextOwner)
    lu.assertEquals(#records(room), 0)
    lu.assertTrue(target:hasSkill("wusheng"))
    lu.assertTrue(target:hasSkill(selected))
    lu.assertFalse(target:hasSkill("#qinggang_sword_skill"))
    lu.assertFalse(nextOwner:hasSkill(selected))

    for _, parentFirst in ipairs({ true, false }) do
      local first = room:printCard("qinggang_sword")
      local second = room:printCard("eight_diagram")
      room:obtainCard(me, { first.id, second.id })
      active.on_use(nil, room, { from = me, tos = { target }, cards = { first.id } })
      local parent = records(room)[1]
      local original = parent.original
      lu.assertTrue(table.contains(skill_candidates(target), original))
      room:handleAddLoseSkills(target, parent.skill == "rende" and "-wusheng" or "-rende")
      lu.assertEquals(skill_candidates(target), { original })
      active.on_use(nil, room, { from = me, tos = { target }, cards = { second.id } })
      local child = records(room)[2]
      lu.assertEquals(child.parent, first.id)
      lu.assertFalse(table.contains(skill_candidates(target), original))
      lu.assertTrue(Fk.skills[original]:isEquipmentSkill(target))
      lu.assertTrue(second:getDynamicDescription(target):find("无视", 1, true) ~= nil)
      room:handleAddLoseSkills(target, "ts__jiba")
      lu.assertTrue(target:hasSkill(original))
      lu.assertFalse(target:hasSkill(child.original))
      room:handleAddLoseSkills(target, "-ts__jiba")
      if parentFirst then
        room:throwCard(first, youpan.name, target, target)
        lu.assertTrue(target:hasSkill(original))
        room:throwCard(second, youpan.name, target, target)
      else
        room:throwCard(second, youpan.name, target, target)
        lu.assertTrue(target:hasSkill(original))
        lu.assertTrue(table.contains(skill_candidates(target), original))
        room:throwCard(first, youpan.name, target, target)
      end
      lu.assertFalse(target:hasSkill(original))
      lu.assertTrue(target:hasSkill(parent.skill))
      lu.assertEquals(#records(room), 0)
      room:handleAddLoseSkills(target, "rende|wusheng")
    end

    local horse = room:printCard("dilu")
    room:obtainCard(me, horse)
    active.on_use(nil, room, { from = me, tos = { target }, cards = { horse.id } })
    local horse_skill = records(room)[1].skill
    lu.assertTrue(string.find(horse:getDynamicDescription(target), "距离+1", 1, true) ~= nil)
    lu.assertTrue(string.find(horse:getDynamicDescription(target), Fk:translate(":" .. horse_skill), 1, true) ~= nil)
    lu.assertTrue(table.find(horse:getEquipSkills(target), function(skill) return skill:getSkeleton().name == horse_skill end) ~= nil)
    room:throwCard(horse, youpan.name, target, target)
    lu.assertEquals(#records(room), 0)
    lu.assertTrue(target:hasSkill(horse_skill))
  end)
end)

return youpan
