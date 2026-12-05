/* Catálogo central das molduras do Matemática Avante.
 * Este arquivo contém os metadados visuais; a moldura equipada continua salva no Supabase.
 */
(function() {
    "use strict";

    const molduras = [
        { id: "bronze", nome: "Bronze", raridade: "Comum", classe: "moldura-bronze" },
        { id: "silver", nome: "Prata", raridade: "Comum", classe: "moldura-prata" },
        { id: "gold", nome: "Ouro", raridade: "Rara", classe: "moldura-ouro" },
        { id: "crystal", nome: "Cristal", raridade: "Épica", classe: "moldura-cristal" },
        { id: "darkness", nome: "Aura das Trevas", raridade: "Mítica", classe: "moldura-trevas" }
    ];

    const porId = Object.freeze(Object.fromEntries(
        molduras.map(moldura => [moldura.id, Object.freeze(moldura)])
    ));

    window.MA_MOLDURAS = Object.freeze({
        lista: Object.freeze(molduras.map(moldura => porId[moldura.id])),
        ids: Object.freeze(molduras.map(moldura => moldura.id)),
        obter(id) {
            return porId[id] || null;
        }
    });
})();
