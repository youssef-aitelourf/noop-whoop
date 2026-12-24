# Coach : toutes les actions, et tout l'historique

Demande : le coach refuse de changer l'heure des aliments d'hier et d'enregistrer une séance de musculation. Il doit pouvoir proposer tout ce que l'app sait modifier, et tout doit rester dans un historique (conversations et actions).

> **Changé le 24 décembre :** l'heure des repas n'est plus suivie. `food` et `edit_food` n'ont plus de `time`, seulement le jour et le repas ; si le modèle en écrit une dans `food`, elle ne sert qu'à trouver le repas. Les séances gardent leur heure.

## Règle qui ne change pas

Le coach propose, l'athlète accepte, corrige ou refuse. Rien n'est écrit sans accord. Les calories d'un aliment viennent de la base, jamais de l'IA.

## Actions (balise `<action>{json}</action>`)

Le dossier donne une référence courte à chaque élément : `F1` aliment, `S1` séance, `W1` pesée, `M1` mémoire. Une référence inconnue rend la proposition inutilisable : elle est ignorée.

| `type` | Champs |
|---|---|
| `goals` | `protein`, `net_carbs`, `fat` |
| `weight` | `kilograms`, `date`? |
| `delete_weight` | `item` |
| `food` | `foods`, `date`? |
| `edit_food` | `items` [réf.], et au moins un de `date`, `time`, `meal`, `grams` (un seul aliment) |
| `delete_food` | `items` [réf.] |
| `session` | `sport` (id), `date`?, `time`?, `minutes`?, `exercises`? [{`name`, `sets`?, `reps`?, `kilograms`?, `note`?}], `note`? |
| `edit_session` | `item`, et les champs de `session` qui changent |
| `delete_session` | `item` |
| `journal` | `date`?, `habits` {clé: bool}, `notes`? |
| `remember` | `category`, `content` |
| `forget` | `item` |

- Dates `AAAA-MM-JJ`, heures `HH:MM`, heure de l'iPhone. Jamais dans le futur, jamais plus de 366 jours en arrière. Un champ faux rend la proposition inutilisable.
- Des aliments de repas différents = plusieurs `edit_food`. 6 propositions au plus par réponse.
- Séance sans heure ou sans durée : 60 minutes, et une heure plausible, avec `isEstimated` ; la carte demande de vérifier. Une séance ne finit pas dans le futur.
- `needsAccount` : sans compte connecté, seules les actions de l'iPhone sont offertes (poids, séances, journal, mémoire).
- `journal` n'est offert que si le journal est activé.
- Le dossier donne le jour, l'heure et le jour de la semaine, les aliments des 7 derniers jours avec leur repas, les séances et pesées récentes, et les dernières décisions.

## Historique

- Une ligne par message et par décision (`CoachLogEvent`), ajoutée et jamais modifiée. Un échec d'enregistrement est aussi une ligne.
- Sur l'iPhone : un fichier à part, écrit tout de suite. Les conversations déjà présentes y entrent au premier lancement.
- Sur le serveur : `coach_log`, envoyé dès que possible, repris après une coupure. Le même `id` n'est jamais ajouté deux fois.
- « Effacer la conversation » vide l'écran, pas l'historique. L'historique a son propre effacement, avec confirmation, sur l'iPhone et le serveur.
- Écran « Historique » dans le menu du coach : Actions et Conversations, par jour.
- Les exemples (données synthétiques) ne sont pas envoyés au serveur.

### API

- `POST /v1/coach/log` `{"events":[{"id","at","kind","payload"}]}`, 100 au plus, réponse 204.
- `GET /v1/coach/log?before=<at>&before_id=<id>&limit=<1..200>` : du plus récent au plus ancien, `{"events":[…],"more":bool}`.
- `DELETE /v1/coach/log` : 204.
- L'export du compte contient l'historique.
- Sur le serveur : `python -m app.admin coach-log --email … [--limit 50]` l'affiche.

## À réussir

1. « Le lactel, bjorg, noix de cajou était à 10h, le pain, Philadelphia, skyr et miel vers 14h, le reste vers 21h » (hier) : trois cartes, puis les bons repas dans Nutrition.
2. « Musculation ce matin : développé incliné haltères 4x8 lourd, tirage vertical 4x8… » : une carte avec les cinq exercices, puis la séance dans les calories dépensées.
3. Avec le modèle DeepSeek V4.1 Flash.
