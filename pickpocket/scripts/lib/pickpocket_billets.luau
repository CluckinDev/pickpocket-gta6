--!strict
-- Sans le module natif : l'argent volé tombe aux pieds du joueur, en vrais billets du jeu (invite, geste et « +$ » sont ceux du jeu).
-- Mêmes appels que le distributeur de WAiNK IT, vus en jeu le 30/12/2026. GPL-3.0-or-later.
local Billets = {}

local AUCUN = string.rep("\0", 16)
local SORTES = { "PICKUP_PED_CASH_DROP", "PICKUP_MONEY_VARIABLE" }
local MODELES = { "prop_am_cs_cash_folded_01a", "prop_am_cs_cash_stack_01a" }
local CREER = "u32,v3,i32,i32,b,u64,i32,f32,h,i32->h"
local PIED = vise.joaat("SKEL_R_Foot")
local DUREE = 180.0 -- s : laissés par terre aussi longtemps, puis retirés

type Tas = { gain: number, x: number, y: number, z: number, t: number, modele: any, essai: number, pick: string?, fait: number, vu: boolean, absent: number? }
local tas: { Tas } = {}

local function appel(nom: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, nom, sig, ...)
end
local function retirer(i: number)
    local q = table.remove(tas, i)
    if q ~= nil and q.pick ~= nil then
        appel("OBJECT::REMOVE_PICKUP", "h->", q.pick)
    end
end

-- Entre le joueur et la victime, à la hauteur du pied du joueur : le sol y est sûr.
function Billets.lacher(ped: string, victime: string, gain: number): boolean
    local okp, x, y = appel("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local okv, vx, vy = appel("ENTITY::GET_ENTITY_COORDS", "h,b->v3", victime, true)
    local os = if PIED >= 0x80000000 then PIED - 0x100000000 else PIED
    local okz, _, _, z = appel("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", ped, os, 0.0, 0.0, 0.0)
    if not okp or not okz or type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then
        return false
    end
    if okv and type(vx) == "number" and type(vy) == "number" then
        local d = math.max(math.sqrt((vx - x) ^ 2 + (vy - y) ^ 2), 0.01)
        local k = math.min(0.45, d / 2) / d
        x, y = x + (vx - x) * k, y + (vy - y) * k
    end
    for _, nom in MODELES do
        local m = vise.mm3_64(nom)
        local ok, bon = appel("STREAMING::IS_MODEL_VALID", "u64->b", m)
        if ok and bon == true then
            appel("STREAMING::REQUEST_MODEL", "u64->", m)
            table.insert(tas, { gain = gain, x = x, y = y, z = z - 0.05, t = 0, modele = m, essai = 1, fait = 0, vu = false })
            return true
        end
    end
    return false
end

-- Rend l'argent qui n'a pas pu tomber (0 le plus souvent), pour le remettre dans la poche de la victime.
function Billets.suivre(dt: number, ped: string, log: (string) -> ()): number
    local perdu = 0
    for i = #tas, 1, -1 do
        local q = tas[i]
        q.t += dt
        if q.pick == nil then
            local ok, pret = appel("STREAMING::HAS_MODEL_LOADED", "u64->b", q.modele)
            if (ok and pret == true) or q.t > 3 then
                local okc, h = appel("OBJECT::CREATE_PICKUP", CREER, vise.joaat(SORTES[q.essai]), q.x, q.y, q.z + 0.03, 0, q.gain, false, q.modele, 0, 0.0, AUCUN, 0)
                if okc and type(h) == "string" and h ~= AUCUN then
                    q.pick, q.fait, q.vu, q.absent = h, q.t, false, nil
                else
                    log("le jeu ne fait pas de " .. SORTES[q.essai])
                    q.essai += 1
                end
            end
        else
            local ok, la = appel("OBJECT::DOES_PICKUP_EXIST", "h->b", q.pick)
            local oko, objet = appel("OBJECT::GET_PICKUP_OBJECT", "h->h", q.pick)
            local present = ok and la == true and oko and type(objet) == "string" and objet ~= AUCUN
            if present then
                local oke, e = appel("ENTITY::DOES_ENTITY_EXIST", "h->b", objet)
                present = oke and e == true
            end
            local okp, x, y = appel("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
            local loin = if okp and type(x) == "number" and type(y) == "number" then math.sqrt((x - q.x) ^ 2 + (y - q.y) ^ 2) else 0
            if present then
                q.absent = nil
                if not q.vu then
                    q.vu = true
                    log(string.format("%d $ par terre (%s), %.1f s après le vol", q.gain, SORTES[q.essai], q.t))
                end
                if q.t > DUREE or loin > 60 then
                    log(string.format("%d $ laissés par terre", q.gain))
                    retirer(i)
                end
            elseif q.vu then
                -- Pris : l'objet disparaît, le jeu garde encore la fiche. Loin, il peut manquer pour une autre raison.
                q.absent = q.absent or q.t
                if q.t - (q.absent :: number) > 2 then
                    log(string.format(if loin < 4 then "%d $ ramassés" else "%d $ disparus, vous n'étiez pas à côté", q.gain))
                    retirer(i)
                end
            elseif q.t - q.fait > 2 then
                appel("OBJECT::REMOVE_PICKUP", "h->", q.pick)
                log(SORTES[q.essai] .. " n'est pas apparu")
                q.pick = nil
                q.essai += 1
            end
        end
        if q.pick == nil and q.essai > #SORTES then
            perdu += q.gain
            table.remove(tas, i)
        end
    end
    return perdu
end

function Billets.ranger()
    for i = #tas, 1, -1 do
        retirer(i)
    end
end

return Billets
