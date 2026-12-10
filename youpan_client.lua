local M = {}

function M.equipmentSkillDescription(skill, player, lang)
  local skel = skill and skill:getSkeleton()
  local equipName = skel and skel.attached_equip
  if equipName then
    local cardDesc = Fk:getDescription(equipName, lang, player)
    local labels = {
      "武器技能", "防具技能", "坐骑技能", "宝物技能", "装备技能",
      "Weapon Skill", "Armor Skill", "Mount Skill", "Treasure Skill", "Equipment Skill",
      "Weapon skill", "Armor skill", "Mount skill", "Treasure skill", "Equipment skill",
    }
    for _, label in ipairs(labels) do
      local start, delimiterLength
      for _, lineBreak in ipairs({ "<br />", "<br/>", "<br>" }) do
        for _, colon in ipairs({ "：", ": " }) do
          local prefix = lineBreak .. "<b>" .. label .. "</b>" .. colon
          start = cardDesc:find(prefix, 1, true)
          if start then
            delimiterLength = #prefix
            break
          end
        end
        if start then break end
      end
      if start then
        local body = cardDesc:sub(start + delimiterLength)
        local nextLine = body:find("<br", 1, true)
        if nextLine then body = body:sub(1, nextLine - 1) end
        return body
      end
    end
  end
  return Fk:getDescription(skill.name, lang, player)
end

function M.transform(skills, id, player, swaps)
  skills = skills or {}
  swaps = type(swaps) == "table" and swaps or {}

  -- The role skill exchanged onto the card is now presented on that card, not
  -- duplicated as a character-sheet skill.
  skills = table.filter(skills, function(entry)
    return not table.find(swaps, function(rec)
      return rec.wearer == id and rec.skill == entry.orig_name
    end)
  end)

  -- The equipment's original skill was moved to the character side. Show its
  -- actual name and description even when it is an attached, hidden # skill.
  for _, rec in ipairs(swaps) do
    if rec.owner == id and rec.original and Fk.skills[rec.original]
      and not table.find(swaps, function(other) return other.parent ~= nil and other.parent == rec.id end)
      and not table.find(skills, function(entry) return entry.orig_name == rec.original end) then
      local skill = Fk.skills[rec.original]
      local skel = skill:getSkeleton()
      table.insert(skills, {
        name = Fk:getSkillName(skel.name, nil, player, true),
        description = M.equipmentSkillDescription(skill, player),
        orig_name = skel.name,
        related_skills = skel.related_skills or {},
      })
    end
  end
  return skills
end

local function hookClientUtil(modName)
  local ok, util = pcall(require, modName)
  if not ok or type(util) ~= "table" or type(util.getPlayerSkills) ~= "function" then
    return false
  end
  if util.ts__youpan_client then return true end
  util.ts__youpan_client = true

  local original = util.getPlayerSkills
  util.getPlayerSkills = function(self, id)
    local skills = original(self, id) or {}
    local player = ClientInstance and ClientInstance:getPlayerById(id)
    local room = Fk:currentRoom()
    local swaps = room and room:getBanner("ts__youpan_swaps") or {}
    if not player then return skills end
    return M.transform(skills, id, player, swaps)
  end
  return true
end

function M.hook(base)
  local hooked = hookClientUtil("packages.freekill-core.ltk.client.util")
  hooked = hookClientUtil("ltk.client.util") or hooked
  if hooked or not base or base.ts__youpan_client then return end
  base.ts__youpan_client = true
end

return M
