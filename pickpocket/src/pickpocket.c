/* Pickpocket : inscrit le dossier scripts/ de ce mod auprès de VISE, et verse les gains par la transaction
 * de crédit du jeu, celle qui affiche son « +$ » (VISE::_ADD_CASH change le montant sans rien annoncer).
 * Le script dépose sa demande {"credit":{"credit_id":n,"money":m}} dans son fichier vise.storage.
 * Appel repris de moneyAdd (ViceHook, https://github.com/0x000NULL/vicehook). mod.toml doit contenir requires = ["vise"],
 * pour que VISE soit chargé avant et reçoive le message.
 *
 * Compiler : cc -shared -fPIC -O2 -Wall -Wextra -fvisibility=hidden pickpocket.c -o ../libpickpocket.so
 */
#include "pengvin_mod.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define LOG(h, niveau, texte) (h)->log((h)->ctx, (niveau), PENGVIN_UTF8_LIT(texte))

/* Adresses de la version 1.0.2.1, vérifiées par leurs octets avant tout appel. */
#define RVA_CREDIT     0x011FC930u /* (inventaire, &transaction, objet, montant, motif, options) */
#define RVA_INVENTAIRE 0x02EDE700u /* () -> inventaire du joueur */
#define RVA_AUCUNE     0x0AB3CD80u /* numéro « pas de transaction » */
#define ARGENT 0x7C407083u /* CURRENCY_CASH */
#define MOTIF  0xBC9403C8u /* motif « gain » */
#define MONTANT_MAX 1000

static const pengvin_host_api_t *hote;
static char chemin[4096];
static long dernier = -1; /* dernière demande vue ; -1 : pas encore lu */
static double attente;
static bool pret;

static void noter(pengvin_log_level_t niveau, const char *texte) {
    hote->log(hote->ctx, niveau, (pengvin_utf8_t){(const uint8_t *)texte, strlen(texte)});
}

static bool octets(uint32_t rva, const uint8_t *attendu, size_t n) {
    uint8_t lu[16];
    return n <= sizeof lu && hote->memory.read(hote->title_base + rva, lu, n) && !memcmp(lu, attendu, n);
}

static bool verser(long montant) {
    static const uint8_t options[8];
    uint64_t inv = 0, requete = 0, args[6];
    uint32_t aucune = 0, tx, signal = 0;
    if (!hote->memory.call_win64(hote->title_base + RVA_INVENTAIRE, NULL, 0, &inv, &signal) || inv < 0x10000 ||
        !hote->memory.read((uintptr_t)inv + 0x198, (uint8_t *)&requete, sizeof requete) || requete < 0x10000 ||
        !hote->memory.read(hote->title_base + RVA_AUCUNE, (uint8_t *)&aucune, sizeof aucune)) {
        return false;
    }
    tx = aucune;
    args[0] = requete;
    args[1] = (uint64_t)(uintptr_t)&tx;
    args[2] = ARGENT;
    args[3] = (uint64_t)montant;
    args[4] = MOTIF;
    args[5] = (uint64_t)(uintptr_t)options;
    return hote->memory.call_win64(hote->title_base + RVA_CREDIT, args, 6, NULL, &signal) && tx != aucune;
}

static bool nombre(const char *json, const char *cle, long *out) {
    const char *p = strstr(json, cle);
    char *fin;
    if (!p) return false;
    p += strlen(cle);
    p += strspn(p, " \t\r\n:");
    *out = strtol(p, &fin, 10);
    return fin != p;
}

static void tick(uintptr_t user, uint32_t frame, double dt, bool joueur_pret) {
    (void)user; (void)frame;
    if (!pret || !joueur_pret || (attente += dt) < 0.1 || !hote->natives.on_script_thread()) return;
    attente = 0;
    char json[1024];
    long id = 0, montant = 0;
    FILE *f = fopen(chemin, "rb");
    if (f) {
        json[fread(json, 1, sizeof json - 1, f)] = 0;
        fclose(f);
        if (!nombre(json, "\"credit_id\"", &id) || !nombre(json, "\"money\"", &montant)) return;
    }
    if (dernier < 0) { dernier = id; return; } /* demande d'une partie précédente */
    if (id == dernier) return;
    dernier = id;
    if (montant < 1 || montant > MONTANT_MAX) return; /* 0 : demande annulée par le script */
    char texte[96];
    const bool ok = verser(montant);
    snprintf(texte, sizeof texte, ok ? "+%ld $ versés par le jeu" : "le jeu a refusé le versement de %ld $", montant);
    noter(ok ? PENGVIN_LOG_INFO : PENGVIN_LOG_WARN, texte);
}

static void preparer_versement(void) {
    static const uint8_t credit[] = {0x4D, 0x85, 0xC9, 0x0F, 0x8F};
    static const uint8_t inventaire[] = {0x48, 0x8B, 0x05, 0x31, 0x87, 0xC7, 0x07, 0x48};
    const int n = snprintf(chemin, sizeof chemin, "%.*s/../vise/scripts/.data/pickpocket.json",
                           (int)hote->data_dir.len, (const char *)hote->data_dir.data);
    pret = n > 0 && (size_t)n < sizeof chemin && octets(RVA_CREDIT, credit, sizeof credit) &&
           octets(RVA_INVENTAIRE, inventaire, sizeof inventaire);
    noter(pret ? PENGVIN_LOG_INFO : PENGVIN_LOG_WARN,
          pret ? "versement par le jeu : prêt" : "versement par le jeu : version inconnue, VISE s'en charge");
}

__attribute__((visibility("default")))
bool pengvin_mod_entry(const pengvin_host_api_t *h, pengvin_mod_callbacks_t *cb) {
    if (!h || !cb || h->abi_version != PENGVIN_MOD_ABI_VERSION ||
        h->size < offsetof(pengvin_host_api_t, actions_ext)) {
        return false;
    }
    /* Le chemin est placé tel quel dans du JSON : on refuse ce qu'il faudrait échapper. */
    for (size_t i = 0; i < h->mod_dir.len; i++) {
        const uint8_t c = h->mod_dir.data[i];
        if (c < 0x20 || c == '"' || c == '\\') {
            LOG(h, PENGVIN_LOG_ERROR, "chemin du mod non pris en charge");
            return false;
        }
    }
    char json[4096];
    const int n = h->mod_dir.len == 0 || h->mod_dir.len > 4000 ? -1
        : snprintf(json, sizeof json, "{\"dir\":\"%.*s/scripts\"}", (int)h->mod_dir.len,
                   (const char *)h->mod_dir.data);
    if (n <= 0 || (size_t)n >= sizeof json) {
        LOG(h, PENGVIN_LOG_ERROR, "chemin du mod vide ou trop long");
        return false;
    }
    const pengvin_utf8_t message = {(const uint8_t *)json, (size_t)n};
    if (!h->events.emit(h->events.ctx, PENGVIN_UTF8_LIT("vise:register_scripts"), message, 0)) {
        LOG(h, PENGVIN_LOG_ERROR, "VISE n'a pas pu être prévenu : scripts non chargés");
        return false;
    }
    LOG(h, PENGVIN_LOG_INFO, "scripts confiés à VISE");
    hote = h;
    preparer_versement();
    cb->tick = tick;
    return true;
}
