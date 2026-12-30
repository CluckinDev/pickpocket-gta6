--!strict
-- Pickpocket : approchez un passant par derrière, l'invite « PICKPOCKET » apparaît sur lui.
-- De face ou de côté, rien ne s'affiche.
--   Réussite : quelques dizaines de dollars dans le portefeuille (par terre sans le module natif) ; il ne remarque rien.
--   Échec : il se retourne vers vous puis s'enfuit ou se bat.
--   Témoins : les passants qui vous voient faire réagissent comme à une agression (scène grave),
--   même si le vol réussit ; et un volé peut s'apercevoir plus tard qu'on l'a détroussé.
--   Un policier qui voit la scène (réussie ou non) : étoile (mod Police, « police.delit »).
-- Chaque passant ne se fait détrousser qu'une fois. Pas de policiers, pas de passants en voiture.
-- Jamais d'invite en combat ni avec une étoile : son bouton sert alors à autre chose (22/12).
-- L'invite est à maintenir ; pendant le maintien, le bras droit s'approche de la poche (22/12).
-- Script VISE (Luau). GPL-3.0-or-later.

local Prompt = require("prompt_helpers")
local Billets = require("pickpocket_billets")

local function log(m: string)
    vise.log("pickpocket: " .. m)
end

local function appel(nom: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, nom, sig, ...)
end

-- Réglages -----------------------------------------------------------------------------------------
local DISTANCE = 1.6 -- m : assez près pour glisser la main dans sa poche
local DOS = 50.0 -- degrés : vous devez être dans un cône de ±50° derrière lui
local CHANCE = 0.7 -- réussite si personne d'autre ne s'en mêle
-- Gain : 14 $ en moyenne. 90 % : 4–16 $ ; 9 % : 20–50 $ ; 1 % : 100–250 $ (un portefeuille bien garni).
local function tirer_gain(): number
    local t = math.random()
    if t < 0.01 then
        return math.random(100, 250)
    elseif t < 0.10 then
        return math.random(20, 50)
    end
    return math.random(4, 16)
end
local ATTENTE = 2.0 -- s entre deux tentatives
local PORTEFEUILLE = 0x96F2DE61
local GROUPE_POLICE = 0xA49E591C
local AUCUN = string.rep("\0", 16)

-- Outils -----------------------------------------------------------------------------------------
local function joueur(): string?
    local ok, ped = appel("PLAYER::PLAYER_PED_ID", "->h")
    if ok and type(ped) == "string" and ped ~= AUCUN then
        return ped
    end
    return nil
end

local function existe(h: string): boolean
    local _, e = appel("ENTITY::DOES_ENTITY_EXIST", "h->b", h)
    return e == true
end

local function position(e: string): (number?, number?, number?)
    local ok, x, y, z = appel("ENTITY::GET_ENTITY_COORDS", "h,b->v3", e, true)
    if ok and type(x) == "number" then
        return x, y, z
    end
    return nil, nil, nil
end

local function en_vehicule(p: string): boolean
    local _, v = appel("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", p, false, false, false)
    return v == true
end

-- Au sol (mort, assommé, à terre) : c'est la fouille du jeu, « LOOT », qui s'en charge.
local OS_TETE_, OS_BASSIN_ = vise.joaat("SKEL_Head"), vise.joaat("SKEL_Pelvis")
local function au_sol(p: string): boolean
    for _, nom in { "ENTITY::IS_ENTITY_DEAD", "PED::IS_PED_INCAPACITATED", "PED::_IN_DOWNED_MOTION_STATE", "PED::IS_PED_RAGDOLL" } do
        local ok, v = appel(nom, "h->b", p)
        if ok and v == true then
            return true
        end
    end
    local h = { 0, 0 }
    for i, os in { OS_TETE_, OS_BASSIN_ } do
        local ok, _, _, z = appel("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", p, if os >= 0x80000000 then os - 0x100000000 else os, 0.0, 0.0, 0.0)
        if not ok or type(z) ~= "number" then
            return false
        end
        h[i] = z
    end
    return h[1] - h[2] < 0.35 -- la tête à la hauteur du bassin : couché
end
local function cible_possible(p: string, ped: string): boolean
    if p == ped or not existe(p) or en_vehicule(p) then
        return false
    end
    local _, humain = appel("PED::IS_PED_HUMAN", "h->b", p)
    local mort = au_sol(p)
    local _, joueur_ = appel("PED::IS_PED_A_PLAYER", "h->b", p)
    local _, a_terre = appel("PED::IS_PED_RAGDOLL", "h->b", p)
    local _, groupe = appel("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", p)
    return humain == true and mort ~= true and joueur_ ~= true and a_terre ~= true and groupe ~= GROUPE_POLICE
end

-- Vous êtes dans son dos : proche, et dans le cône arrière de son regard. Distance renvoyée.
local function dans_son_dos(p: string, ped: string): number?
    local px, py, pz = position(p)
    local jx, jy, jz = position(ped)
    if px == nil or py == nil or pz == nil or jx == nil or jy == nil or jz == nil then
        return nil
    end
    local dx, dy = jx - px, jy - py
    local d = math.sqrt(dx * dx + dy * dy)
    if d > DISTANCE or math.abs(jz - pz) > 1.0 or d < 0.05 then
        return nil
    end
    local _, cap = appel("ENTITY::GET_ENTITY_HEADING", "h->f32", p) -- radians
    if type(cap) ~= "number" then
        return nil
    end
    -- Son regard : (-sin, cos). Derrière lui = sens opposé.
    local devant = (-math.sin(cap) * dx + math.cos(cap) * dy) / d
    if devant > -math.cos(math.rad(DOS)) then
        return nil
    end
    return d
end

-- Personnages autour (tableau du jeu, lu sans risque, comme dans police.luau).
local function autour(ped: string): { string }
    local res: { string } = {}
    local sortie = buffer.create(16)
    local ok = appel("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", ped, sortie, -1)
    if not ok then
        return res
    end
    local adresse = buffer.readu32(sortie, 0) + buffer.readu32(sortie, 4) * 0x100000000
    if adresse == 0 then
        return res
    end
    local tete = vise.memory.read(adresse, 16)
    if tete == nil then
        return res
    end
    local capacite = math.clamp(buffer.readu32(tete, 12), 0, 128)
    local contenu = vise.memory.read(adresse, 8 + 16 * (capacite + 1))
    if contenu == nil then
        return res
    end
    local i = 8
    while i + 16 <= buffer.len(contenu) do
        local h = buffer.readstring(contenu, i, 16)
        if h ~= AUCUN and h ~= ped then
            table.insert(res, h)
        end
        i += 16
    end
    return res
end

-- Vous vous battez : coups, tirs, étoile, ou quelqu'un autour vous attaque.
local CALME = 5.0 -- s sans combat avant que l'invite revienne
local function en_combat(ped: string, voisins: { string }): string?
    local ok, etoiles = appel("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped)
    if ok and type(etoiles) == "number" and etoiles > 0 then
        return "recherché"
    end
    for _, nom in { "PED::IS_PED_IN_MELEE_COMBAT", "PED::IS_PED_SHOOTING" } do
        local okm, oui = appel(nom, "h->b", ped)
        if okm and oui == true then
            return "vous vous battez"
        end
    end
    for _, p in voisins do
        local okc, oui = appel("PED::IS_PED_IN_COMBAT", "h,h->b", p, ped)
        if okc and oui == true then
            return "on vous attaque"
        end
    end
    return nil
end

-- État -----------------------------------------------------------------------------------------
local deja: { [string]: boolean } = {} -- passants déjà détroussés (ou ratés)
local cible: string? = nil
local invite: number? = nil
local chrono = 0.0
local pause = 0.0
local calme = 0.0 -- s restantes avant le retour de l'invite après un combat

-- 22/12 : l'invite « maintenir » du jeu, accrochée au passant. Le jeu range ses définitions d'invites dans une
-- table triée (entrées de 0x150 octets : numéro, puis à +8 le bouton et à +0x20 le type ; type 3 = maintien).
-- On y prend celle qui ressemble le plus à l'invite d'appui habituelle, avec le même bouton. Lecture seule.
local TABLE_DEFINITIONS, TAILLE_DEFINITION, TYPE_MAINTIEN = 0x14A9B3EB8, 0x150, 3
local DEFINITION_APPUI = Prompt.DEFINITION
local candidates: { { num: number, ecart: number } } = {}
local definition_maintien: number? = nil
local invite_maintien = false
local geste = 0.0 -- s depuis le début du maintien
local geste_note = 9.0 -- distance main-cible la plus courte
local depart: { number }? = nil -- position de la main au début du geste

local function lire(adresse: number, taille: number): buffer?
    local ok, b = pcall(vise.memory.read, adresse, taille)
    return if ok and type(b) == "buffer" and buffer.len(b) >= taille then b else nil
end

local function chercher_definitions()
    local tete = lire(TABLE_DEFINITIONS, 16)
    if tete == nil then
        log("invites du jeu : table illisible")
        return
    end
    local debut = buffer.readu32(tete, 0) + buffer.readu32(tete, 4) * 0x100000000
    local nombre = buffer.readu16(tete, 8)
    local toutes: { buffer } = {}
    local modele: buffer? = nil
    for i = 0, nombre - 1 do
        local d = lire(debut + i * TAILLE_DEFINITION, TAILLE_DEFINITION)
        if d ~= nil then
            table.insert(toutes, d)
            if buffer.readu32(d, 0) == DEFINITION_APPUI then
                modele = d
            end
        end
    end
    if modele == nil then
        log(string.format("invites du jeu : %d définitions, invite d'appui introuvable", #toutes))
        return
    end
    local m = modele :: buffer
    local maintiens = 0
    for _, d in toutes do
        if buffer.readu32(d, 0x20) == TYPE_MAINTIEN then
            maintiens += 1
            if buffer.readu32(d, 8) == buffer.readu32(m, 8) then
                local ecart = 0
                for o = 12, TAILLE_DEFINITION - 4, 4 do
                    if buffer.readu32(d, o) ~= buffer.readu32(m, o) then
                        ecart += 1
                    end
                end
                table.insert(candidates, { num = buffer.readu32(d, 0), ecart = ecart })
            end
        end
    end
    table.sort(candidates, function(a, b)
        return if a.ecart ~= b.ecart then a.ecart < b.ecart else a.num < b.num
    end)
    local noms = {}
    for i = 1, math.min(6, #candidates) do
        table.insert(noms, string.format("0x%08X (écart %d)", candidates[i].num, candidates[i].ecart))
    end
    log(string.format("invites du jeu : %d définitions, type de l'appui %d, %d à maintenir dont %d sur le même bouton : %s",
        #toutes, buffer.readu32(m, 0x20), maintiens, #candidates, table.concat(noms, ", ")))
end
chercher_definitions()

local function numero_os(nom: string): number -- le jeu attend un entier signé
    local h = vise.joaat(nom)
    return if h >= 0x80000000 then h - 0x100000000 else h
end
local OS_MAIN, OS_EPAULE, OS_BASSIN = numero_os("SKEL_R_Hand"), numero_os("SKEL_R_UpperArm"), numero_os("SKEL_Pelvis")

local function os_en(p: string, os: number): (number?, number, number)
    local ok, x, y, z = appel("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", p, os, 0.0, 0.0, 0.0)
    if ok and type(x) == "number" then
        return x, y, z
    end
    return nil, 0, 0
end

-- L'invite sur le passant : à maintenir si le jeu l'accepte, sinon l'appui habituel.
local function creer_invite(p: string): (number?, string?)
    invite_maintien = false
    for i = 1, math.min(6, #candidates) do
        local num = definition_maintien or candidates[i].num
        Prompt.DEFINITION = num
        local id, err = Prompt.on(p, "PICKPOCKET", 0, 0, -0.45)
        Prompt.DEFINITION = DEFINITION_APPUI
        if id ~= nil then
            if definition_maintien == nil then
                definition_maintien = num
                log(string.format("invite à maintenir : définition 0x%08X acceptée", num))
            end
            invite_maintien = true
            return id, err
        end
        if definition_maintien ~= nil then
            break
        end
    end
    return Prompt.on(p, "PICKPOCKET", 0, 0, -0.45)
end

-- Le bras droit va de sa position actuelle vers la poche arrière, en douceur ; relâché, le jeu le ramène.
local function guider_bras(ped: string, p: string, dt: number, avance: number)
    local mx, my, mz = os_en(ped, OS_MAIN)
    local ex, ey, ez = os_en(ped, OS_EPAULE)
    local bx, by, bz = os_en(p, OS_BASSIN)
    if mx == nil or ex == nil or bx == nil then
        return
    end
    if depart == nil then
        depart = { mx - ex, my - ey, mz - ez }
        geste, geste_note = 0, 9
        appel("PED::SET_PED_CAN_ARM_IK", "h,b->", ped, true)
    end
    geste += dt
    -- La poche : à la hauteur du bassin, 12 cm vers vous.
    local vx, vy = ex - bx, ey - by
    local n = math.max(math.sqrt(vx * vx + vy * vy), 0.01)
    local tx, ty, tz = bx + vx / n * 0.12 - ex, by + vy / n * 0.12 - ey, bz - 0.02 - ez
    local portee = 0.60 / math.max(0.60, math.sqrt(tx * tx + ty * ty + tz * tz)) -- longueur du bras
    local k = math.clamp(math.max(geste / 0.6, avance * 1.4), 0, 1)
    k = k * k * (3 - 2 * k)
    local d = depart :: { number }
    local cx = ex + d[1] + (tx * portee - d[1]) * k
    local cy = ey + d[2] + (ty * portee - d[2]) * k
    local cz = ez + d[3] + (tz * portee - d[3]) * k
    appel("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", ped, 4, AUCUN, -1, cx, cy, cz, 2, 120, 250)
    geste_note = math.min(geste_note, math.sqrt((mx - cx) ^ 2 + (my - cy) ^ 2 + (mz - cz) ^ 2) + (if k < 1 then 1 else 0))
end

local function finir_geste(pourquoi: string)
    if depart ~= nil then
        log(string.format("geste %.2f s, %s, main à %s de la cible au plus près", geste, pourquoi,
            if geste_note < 1 then string.format("%.0f cm", geste_note * 100) else "? (trop court)"))
        depart = nil
    end
end

local function retirer_invite()
    if invite ~= nil then
        Prompt.remove(invite)
        invite = nil
    end
    finir_geste("invite retirée")
    cible = nil
end

-- Réactions de la victime et des témoins : laissées au jeu. Le vol est annoncé au jeu comme un
-- événement « choquant » (EVENT::_CREATE_SHOCKING_EVENT), comme ses propres scripts le font quand vous
-- bousculez ou insultez quelqu'un (capture du 19/12) ; chaque passant alentour y réagit ensuite selon
-- sa personnalité (peur, colère, appel à la police…).
-- Bloc de 0xA0 octets relevé dans le jeu : +0x00 type d'événement, +0x04 auteur (poignée de 16 octets),
-- +0x54.. rayons (15, 10, 15 m), le reste tel que le jeu l'écrit.
-- Le jeu émet ces deux événements ensemble quand vous bousculez quelqu'un (capture du 19/12, même
-- instant) : 0x80 perçu jusqu'à 25 m, 0xB9 tout près (1 m). On émet la même paire pour le vol.
local EVENEMENTS: { string } = {
    "800000002F1A6F6A1A1714581173266B98000200000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000C841000080BF00000000000080BF000080BF000080BF000080BF000080BF00003443FFFFFFFFFFFFFFFF00000100000000000000000000000000000080BF000000000000000000000000",
    "B90000002F1A6F6A1A1714581173266B98000200000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000803F000080BF00000000000080BF000080BF000080BF000080BF000080BF00003443FFFFFFFFFFFFFFFF00000100000000000000000000000000000080BF000000000000000000000000",
}

-- Vol raté : la victime crie, la scène porte beaucoup plus loin. Variante du même événement 0x80 que le
-- jeu émet pour une scène plus grave (portées 120 / 85 / 55 m, capture du 19/12).
local EVENEMENT_GRAVE = "800000002F1A6F6A1A171458F673266BC4010200000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000F0420000AA4200005C420000A040000080BF000080BF000080BF0000004000003443FFFFFFFFFFFFFFFF00000000000001000000000000000000000080BF000000000000000000000000"

-- Un passant vous voit-il faire ? Devant lui (±60°), à portée, et rien entre vous (test du jeu).
local PORTEE_TEMOIN = 25.0 -- m
local MAX_TEMOINS = 8
local function voit(p: string, ped: string): boolean
    local px, py, pz = position(p)
    local jx, jy, jz = position(ped)
    if px == nil or py == nil or pz == nil or jx == nil or jy == nil or jz == nil then
        return false
    end
    local dx, dy = jx - px, jy - py
    local d = math.sqrt(dx * dx + dy * dy + (jz - pz) ^ 2)
    if d > PORTEE_TEMOIN then
        return false
    end
    if d > 3.0 then -- tout près, il entend et sent : pas besoin de regarder
        local _, cap = appel("ENTITY::GET_ENTITY_HEADING", "h->f32", p)
        if type(cap) == "number" then
            local devant = (-math.sin(cap) * dx + math.cos(cap) * dy) -- cap en radians, comme plus haut
                 / math.max(math.sqrt(dx * dx + dy * dy), 0.01)
            if devant < math.cos(math.rad(60)) then
                return false
            end
        end
    end
    local okl, degage = appel("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", p, ped, true, true)
    return not (okl and degage == false)
end

local function temoins(victime: string, ped: string): { string }
    local liste: { string } = {}
    for _, p in autour(ped) do
        if #liste >= MAX_TEMOINS then
            break
        end
        if p ~= victime and cible_possible(p, ped) and voit(p, ped) then
            table.insert(liste, p)
        end
    end
    return liste
end

-- Volé qui s'aperçoit plus tard du vol (réussi) : il fouille ses poches quelques secondes après.
local CHANCE_DECOUVERTE = 0.3
local decouvertes: { { victime: string, delai: number } } = {}
-- Scène grave : la victime continue de crier quelques secondes, le jeu réémet l'événement.
local echos: { { victime: string, delai: number, reste: number } } = {}

local function signaler_au_jeu(victime: string, joueur_ped: string, vu: boolean, autres: { string }?, echo: boolean?)
    local ids: { string } = {}
    local liste = if vu then { EVENEMENT_GRAVE, EVENEMENTS[2] } else EVENEMENTS
    local premier: number? = nil
    for _, modele in liste do
        local b = buffer.create(0xA0)
        for i = 0, 0x9F do
            buffer.writeu8(b, i, tonumber(string.sub(modele, i * 2 + 1, i * 2 + 2), 16) :: number)
        end
        buffer.writestring(b, 4, joueur_ped, 16)
        local ok, id = appel("EVENT::_CREATE_SHOCKING_EVENT", "buf->i32", b)
        table.insert(ids, string.format("0x%s:%s", string.sub(modele, 1, 2), if ok then tostring(id) else "échec"))
        if ok and type(id) == "number" and id > 0 and premier == nil then
            premier = id
        end
    end
    -- Vol raté : la victime ne « perçoit » pas l'événement au hasard, on le lui adresse directement ; c'est
    -- le jeu qui choisit sa réaction (peur, colère, fuite…) selon sa personnalité.
    -- Écho (la victime crie encore) : l'événement seul, sans interrompre ce que le jeu fait déjà faire.
    if vu and premier ~= nil and not echo then
        appel("TASK::TASK_SHOCKING_EVENT_REACT", "h,i32,b->", victime, premier, false)
        -- Les témoins qui ont vu la scène la reçoivent aussi directement (même événement grave) ; leur
        -- réaction (fuite, cris, appel, intervention…) reste celle que le jeu leur donne.
        for _, t in autres or {} do
            appel("TASK::TASK_SHOCKING_EVENT_REACT", "h,i32,b->", t, premier, false)
        end
    end
    log(string.format("vol %s signalé au jeu (%s, %d témoin(s))", if vu then "grave" else "discret",
        table.concat(ids, ", "), #(autres or {})))
end

local BANQUE = 0x545AA73A -- PATHSET_PLAYER_CURRENCY_BANK
local function noter_soldes(quand: string)
    local _, l = appel("VISE::_ADD_CASH", "u32,i64->i64", PORTEFEUILLE, 0)
    local _, b = appel("VISE::_ADD_CASH", "u32,i64->i64", BANQUE, 0)
    log(string.format("soldes %s : portefeuille %s $, banque %s $", quand, tostring(l), tostring(b)))
end

local function solde(compte: number): number
    local ok, n = appel("VISE::_ADD_CASH", "u32,i64->i64", compte, 0)
    return if ok and type(n) == "number" and n >= 0 then n else 0
end

-- Avec le module natif (src/pickpocket.c, Linux) : il lit cette demande et crédite le portefeuille par la transaction du
-- jeu, qui affiche son « +$ ». Sans réponse, il n'est pas là (Windows) : l'argent tombe par terre, en billets du jeu.
-- On n'écrit jamais nous-mêmes dans le portefeuille.
local REPONSE = 1.5 -- s : le module répond en un dixième de seconde
local sans_module = false
local force = false -- essai du menu : faire comme si le module n'était pas là
local annonce = false
local versement: { gain: number, avant: number, delai: number, victime: string }? = nil
local function demander(gain: number)
    local prec = vise.storage.get("credit")
    local id = (if type(prec) == "table" and type(prec.credit_id) == "number" then prec.credit_id else 0) + 1
    vise.storage.set("credit", { credit_id = id, money = gain })
end

local function par_terre(ped: string, victime: string, gain: number)
    if not Billets.lacher(ped, victime, gain) then
        log("billets impossibles : l'argent reste dans sa poche")
        appel("ENTITY::_SET_LOOT_CASH_AMOUNT", "h,i32->b", victime, gain)
    elseif not annonce then
        annonce = true
        pcall((vise :: any).gameui.notice, "tip", "The cash is on the ground. Pick it up.", "", nil, 5)
    end
end

local function verser(ped: string, victime: string, gain: number)
    if gain <= 0 then
        return
    elseif sans_module or force then
        par_terre(ped, victime, gain)
    else
        versement = { gain = gain, avant = solde(PORTEFEUILLE), delai = REPONSE, victime = victime }
        demander(gain)
    end
end

local function suivre_versement(dt: number, ped: string)
    if Billets.suivre(dt, ped, log) > 0 then
        log("les billets n'ont pas pu tomber")
    end
    local v = versement
    if v == nil then
        return
    end
    v.delai -= dt
    local maintenant = solde(PORTEFEUILLE)
    if maintenant >= v.avant + v.gain then
        log(string.format("versement de %d $ par le jeu : portefeuille %d -> %d $", v.gain, v.avant, maintenant))
        versement = nil
    elseif v.delai <= 0 then
        versement = nil
        demander(0) -- annulée : un module en retard ne paierait pas une deuxième fois
        sans_module = true
        log("module natif absent : l'argent volé tombera par terre")
        par_terre(ped, v.victime, v.gain)
    end
end

local function tenter(p: string, ped: string)
    deja[p] = true
    retirer_invite()
    pause = ATTENTE
    local reussi = math.random() < CHANCE
    local vus = temoins(p, ped)
    if reussi then
        -- L'argent que le jeu a lui-même donné à ce passant (celui qu'il lâche ou donne en braquage).
        -- La somme de la fouille du jeu d'abord : une seule poche, qu'on le vole vivant ou qu'on le fouille ensuite.
        -- -1 : le jeu ne l'a pas encore tirée ; 0 : déjà vidée.
        local okf, fouille = appel("ENTITY::_GET_LEFTOVER_LOOT_CASH_AMOUNT", "h->i32", p)
        local okm, poche = appel("PED::GET_PED_MONEY", "h->i32", p)
        local gain: number
        if okf and type(fouille) == "number" and fouille >= 0 then
            gain = math.min(fouille, 20000)
            log(string.format("poches (somme de la fouille du jeu) : %d $", fouille))
            if gain == 0 then
                pcall((vise :: any).gameui.notice, "tip", "Their pockets are empty.", "", nil, 4000)
            end
        elseif okm and type(poche) == "number" and poche > 0 then
            gain = poche
            appel("PED::SET_PED_MONEY", "h,i32->", p, 0) -- ses poches sont vides désormais
            log(string.format("poches du passant (valeur du jeu) : %d $", poche))
        else
            gain = tirer_gain()
            -- Le jeu ne remplit cette valeur qu'au moment où le passant lâche son argent (0 avant) :
            -- tirage de secours.
            log("argent du passant non défini par le jeu (0) : tirage de secours")
        end
        appel("ENTITY::_SET_LOOT_CASH_AMOUNT", "h,i32->b", p, 0) -- plus rien à trouver en le fouillant
        verser(ped, p, gain)
        pcall(vise.exports.call, "affaires.touche", p) -- Loose Ends : vos empreintes
        if #vus > 0 then
            -- Réussi, mais sous les yeux de passants : ils crient au voleur, la victime l'apprend aussitôt.
            log(string.format("réussi mais vu par %d passant(s)", #vus))
            signaler_au_jeu(p, ped, true, vus)
            table.insert(echos, { victime = p, delai = 1.5, reste = 2 })
        else
            signaler_au_jeu(p, ped, false)
            if math.random() < CHANCE_DECOUVERTE then
                table.insert(decouvertes, { victime = p, delai = 3 + math.random() * 5 })
            end
        end
    else
        log("raté : il vous a senti")
        pcall(vise.exports.call, "affaires.touche", p)
        signaler_au_jeu(p, ped, true, vus)
        table.insert(echos, { victime = p, delai = 1.5, reste = 2 })
    end
    if vise.exports.has("police.delit") then
        local okp, vu = pcall(vise.exports.call, "police.delit", "vol à la tire", 1)
        if okp and vu == true then
            log("un policier a vu le vol")
            return
        end
    end
end

vise.exports.provide("pickpocket.sans_module", function(): boolean
    force = not force
    log("essai sans module : " .. (if force then "oui" else "non"))
    pcall((vise :: any).gameui.notice, "tip", if force then "Pickpocket: the cash falls on the ground." else "Pickpocket: back to normal.", "", nil, 5)
    return true
end)
if type(vise.on_unload) == "function" then
    vise.on_unload(function()
        retirer_invite()
        Billets.ranger()
    end)
end

log("prêt : approchez un passant par derrière pour l'invite « PICKPOCKET »")

local soldes_notes = false
vise.on_tick(function(dt: number)
    if pause > 0 then
        pause -= dt
    end
    if calme > 0 then
        calme -= dt
    end
    local ped = joueur()
    if ped == nil then
        retirer_invite()
        return
    end

    -- Suites d'un vol : découverte tardive par la victime, et victime qui continue de crier.
    for i = #decouvertes, 1, -1 do
        local d = decouvertes[i]
        d.delai -= dt
        if d.delai <= 0 then
            table.remove(decouvertes, i)
            if existe(d.victime) then
                local vx, vy = position(d.victime)
                local jx, jy = position(ped)
                if vx ~= nil and vy ~= nil and jx ~= nil and jy ~= nil and math.sqrt((vx - jx) ^ 2 + (vy - jy) ^ 2) < 40 then
                    log("la victime s'aperçoit du vol")
                    signaler_au_jeu(d.victime, ped, true, temoins(d.victime, ped))
                end
            end
        end
    end
    for i = #echos, 1, -1 do
        local e = echos[i]
        e.delai -= dt
        if e.delai <= 0 then
            if existe(e.victime) then
                signaler_au_jeu(e.victime, ped, true, nil, true)
            end
            e.reste -= 1
            if e.reste <= 0 then
                table.remove(echos, i)
            else
                e.delai = 1.5
            end
        end
    end

    suivre_versement(dt, ped)
    if not soldes_notes then
        soldes_notes = true
        noter_soldes("au chargement")
    end

    if en_vehicule(ped) then
        retirer_invite()
        return
    end

    -- Pendant le maintien, le bras suit l'avancée de la jauge du jeu.
    if invite ~= nil and invite_maintien and cible ~= nil then
        local _, avance = appel("PLAYER::_GET_PLAYER_HOLD_PROGRESS", "i32->f32", invite)
        if type(avance) == "number" and avance > 0 and existe(cible) then
            guider_bras(ped, cible, dt, avance)
        else
            finir_geste("bouton relâché ou maintien terminé")
        end
    end

    -- Appui sur l'invite.
    local c = cible
    if invite ~= nil and c ~= nil and Prompt.pressed(invite) then
        if existe(c) and dans_son_dos(c, ped) ~= nil and not au_sol(c) then
            tenter(c, ped)
        else
            retirer_invite()
        end
        return
    end

    chrono += dt
    if chrono < 0.15 then
        return
    end
    chrono = 0

    -- La cible actuelle est-elle toujours valable ?
    if c ~= nil and (not existe(c) or dans_son_dos(c, ped) == nil or au_sol(c)) then
        retirer_invite()
        c = nil
    end
    if pause > 0 then
        retirer_invite()
        return
    end

    local voisins = autour(ped)
    local combat = en_combat(ped, voisins)
    if combat ~= nil then
        if calme <= 0 then
            log("invite masquée : " .. combat)
        end
        calme = CALME
    end
    if calme > 0 then
        retirer_invite()
        return
    end

    -- Le passant le plus proche dont vous êtes dans le dos.
    local meilleur: string? = nil
    local dmin = math.huge
    for _, p in voisins do
        if not deja[p] then
            local d = dans_son_dos(p, ped)
            if d ~= nil and d < dmin and cible_possible(p, ped) then
                meilleur, dmin = p, d
            end
        end
    end
    if meilleur ~= c then
        retirer_invite()
        if meilleur ~= nil then
            local id, err = creer_invite(meilleur) -- au bassin, sous le centre du personnage
            if id ~= nil then
                invite, cible = id, meilleur
            else
                log("invite impossible : " .. tostring(err))
            end
        end
    end
end)
