local pojie = fk.CreateSkill { name = "ts__pojie" }

Fk:loadTranslationTable {
  ["ts__pojie"] = "破解",
  [":ts__pojie"] = "当你造成/受到伤害时，你可收回〖技霸〗并防止此伤害，然后你可移动场上一张牌。",
  ["#ts__pojie-ask"] = "破解：你可收回〖技霸〗并防止此伤害",
  ["#ts__pojie-move"] = "破解：你可选择两名角色，移动场上一张牌",
}

local function holder(player)
  if player:hasSkill("ts__jiba", true) then return end
  return table.find(player.room.players, function(p)
    return p ~= player and p:getMark("ts__jiba_owner") == player.id and p:hasSkill("ts__jiba", true, true)
  end)
end

local function trigger_spec()
  return {
    anim_type = "defensive",
    can_trigger = function(self, event, target, player, data)
      return target == player and player:hasSkill(pojie.name) and not data.prevented and holder(player) ~= nil
    end,
    on_cost = function(self, event, target, player, data)
      return player.room:askToSkillInvoke(player, { skill_name = pojie.name, prompt = "#ts__pojie-ask" })
    end,
    on_use = function(self, event, target, player, data)
      local room, from = player.room, holder(player)
      if not from then return end
      room:setPlayerMark(from, "ts__jiba_owner", 0)
      room:handleAddLoseSkills(from, "-ts__jiba")
      room:handleAddLoseSkills(player, "ts__jiba")
      data:preventDamage()
      if player.dead or #room:canMoveCardInBoard() == 0 then return end
      local tos = room:askToChooseToMoveCardInBoard(player, {
        skill_name = pojie.name, prompt = "#ts__pojie-move", cancelable = true,
      })
      if #tos == 2 then
        room:askToMoveCardInBoard(player, { target_one = tos[1], target_two = tos[2], skill_name = pojie.name, move_from = tos[1] })
      end
    end,
  }
end

pojie:addEffect(fk.DamageCaused, trigger_spec())
pojie:addEffect(fk.DamageInflicted, trigger_spec())

pojie:addTest(function(room, me)
  local other = room.players[2]
  FkTest.RunAddSkills(me, pojie.name)
  FkTest.setNextReplies(me, { "1", "1" })
  FkTest.runInRoom(function()
    for i = 1, 2 do
      room:handleAddLoseSkills(me, "-ts__jiba")
      room:handleAddLoseSkills(other, "ts__jiba")
      room:setPlayerMark(other, "ts__jiba_owner", me.id)
      local from, to = me, other
      if i == 2 then from, to = other, me end
      local hp = to.hp
      room:damage { from = from, to = to, damage = 1 }
      lu.assertEquals(to.hp, hp)
      lu.assertTrue(me:hasSkill("ts__jiba"))
      lu.assertFalse(other:hasSkill("ts__jiba", true))
    end
  end)
end)

return pojie
