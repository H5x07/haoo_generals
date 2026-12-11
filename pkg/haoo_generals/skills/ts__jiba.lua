local jiba = fk.CreateSkill { name = "ts__jiba" }

Fk:loadTranslationTable {
  ["ts__jiba"] = "技霸",
  [":ts__jiba"] = "你的其余技能无效。出牌阶段，你可将你角色牌上的此技能交给一名其他角色。",
  ["#ts__jiba-active"] = "技霸：将此技能交给一名其他角色",
}

jiba:addEffect("invalidity", {
  global = true,
  recheck_invalidity = true,
  invalidity_func = function(self, player, skill)
    local name = skill:getSkeleton().name
    -- Recast is a card action implemented as an active skill.
    return name ~= jiba.name and name ~= "recast"
      and not skill:isEquipmentSkill(player)
      and player:hasSkill(jiba.name, true)
  end,
})

jiba:addEffect("active", {
  anim_type = "control",
  prompt = "#ts__jiba-active",
  card_num = 0,
  target_num = 1,
  card_filter = Util.FalseFunc,
  can_use = function(self, player)
    return player.phase == Player.Play
  end,
  target_filter = function(self, player, to_select, selected)
    return #selected == 0 and to_select ~= player and not to_select:hasSkill(jiba.name, true)
  end,
  on_use = function(self, room, effect)
    local from, to = effect.from, effect.tos[1]
    if to.dead or to:hasSkill(jiba.name, true) then return end
    local owner = from:getMark("ts__jiba_owner")
    if owner == 0 then owner = from.id end
    room:setPlayerMark(from, "ts__jiba_owner", 0)
    room:setPlayerMark(to, "ts__jiba_owner", owner)
    room:handleAddLoseSkills(from, "-" .. jiba.name)
    room:handleAddLoseSkills(to, jiba.name)
  end,
})

jiba:addTest(function(room, me)
  local target, recipient = room.players[2], room.players[3]
  FkTest.RunAddSkills(me, jiba.name)
  FkTest.runInRoom(function()
    local chain = room:printCard("iron_chain")
    room:obtainCard(me, chain)
    local recast = chain.special_skills[1]
    lu.assertTrue(Fk.skills[recast]:canUse(me))
    local hand_size = me:getHandcardNum()
    room:handleUseCardReply(me, { card = chain.id, targets = {}, special_skill = recast })
    lu.assertEquals(room:getCardArea(chain.id), Card.DiscardPile)
    lu.assertEquals(me:getHandcardNum(), hand_size)

    local sword = room:printCard("qinggang_sword")
    local shield = room:printCard("nioh_shield")
    room:useCard { from = me, tos = { me }, card = sword }
    room:useCard { from = target, tos = { target }, card = shield }
    lu.assertEquals(me:getAttackRange(), 2)
    lu.assertTrue(me:hasSkill("#qinggang_sword_skill"))
    local hp = target.hp
    room:useCard { from = me, tos = { target }, card = Fk:cloneCard("slash", Card.Spade) }
    lu.assertEquals(target.hp, hp - 1)
    local active = table.find(jiba.effect_spec_list, function(e) return e[1] == "active" end)
    active[3].on_use(nil, room, { from = me, tos = { recipient } })
    lu.assertFalse(me:hasSkill(jiba.name, true))
    lu.assertTrue(recipient:hasSkill(jiba.name))
    lu.assertEquals(me:getAttackRange(), 2)
    lu.assertTrue(me:hasSkill("#qinggang_sword_skill"))
    room:useCard { from = me, tos = { target }, card = Fk:cloneCard("slash", Card.Spade) }
    lu.assertEquals(target.hp, hp - 2)
  end)
end)

return jiba
