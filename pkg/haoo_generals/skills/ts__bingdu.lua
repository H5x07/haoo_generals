local bingdu = fk.CreateSkill { name = "ts__bingdu", tags = { Skill.Compulsory } }

Fk:loadTranslationTable {
  ["ts__bingdu"] = "并渎",
  [":ts__bingdu"] = "锁定技，一轮游戏结束时，选择你角色牌上的一个其他有效技能失效。",
  ["#ts__bingdu-choose"] = "并渎：选择你角色牌上的一个其他有效技能，令其失效",
}

local function candidates(player)
  local choices = {}
  local function add(name)
    local skill = Fk.skills[name]
    if name ~= bingdu.name and skill and not skill:isEquipmentSkill(player) and player:hasSkill(skill) then
      table.insertIfNeed(choices, name)
    end
  end

  for _, general in ipairs({ player.general or "", player.deputyGeneral or "" }) do
    local g = Fk.generals[general]
    if g then
      for _, name in ipairs(g:getSkillNameList(true)) do add(name) end
    end
  end

  -- Equipment skills exchanged onto the character side are represented by
  -- hidden attached-equip skills; they are not part of General:getSkillNameList.
  local swaps = player.room and player.room:getBanner("ts__youpan_swaps") or {}
  for _, rec in ipairs(swaps) do
    if rec.owner == player.id and rec.original then add(rec.original) end
  end
  return choices
end

bingdu:addEffect(fk.RoundEnd, {
  anim_type = "negative",
  can_trigger = function(self, event, target, player, data)
    return player:hasSkill(bingdu.name) and #candidates(player) > 0
  end,
  on_use = function(self, event, target, player, data)
    local room, choices = player.room, candidates(player)
    if #choices == 0 then return end
    local choice = room:askToChoice(player, {
      choices = choices, skill_name = bingdu.name, prompt = "#ts__bingdu-choose", cancelable = false,
    })
    if table.contains(choices, choice) then
      room:invalidateSkill(player, choice, nil, bingdu.name)
    end
  end,
})

bingdu:addTest(function(room, me)
  FkTest.RunAddSkills(me, "ts__bingdu|ts__pojie|rende")
  FkTest.runInRoom(function()
    room:setPlayerProperty(me, "general", "ts__lin")
    local sword_skill = "#qinggang_sword_skill"
    room:handleAddLoseSkills(me, sword_skill, nil, false, true)
    room:setBanner("ts__youpan_swaps", { { owner = me.id, wearer = me.id, original = sword_skill, skill = "rende" } })
    FkTest.setNextReplies(me, { { "ts__pojie" } })
    room.logic:trigger(fk.RoundEnd, room.players[2], {})
    lu.assertFalse(me:hasSkill("ts__pojie"))
    lu.assertTrue(me:hasSkill("ts__pojie", true))
    lu.assertTrue(me:hasSkill(sword_skill, true))
    room.logic:trigger(fk.RoundEnd, room.players[2], {})
    lu.assertFalse(me:hasSkill(sword_skill))
    lu.assertTrue(me:hasSkill(sword_skill, true))
    lu.assertTrue(me:hasSkill("rende"))
    lu.assertTrue(me:hasSkill("ts__bingdu"))
    lu.assertEquals(#candidates(me), 0)
  end)
end)

return bingdu
