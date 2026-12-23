# Coach : réponses courtes et visuelles

Demande de Youssef : trop de texte brut dans les réponses, l'IA doit pouvoir afficher elle-même des graphiques.

## Principe

L'IA écrit une balise `<show>{…}</show>` ; l'app la remplace par un visuel natif. L'IA nomme des mesures et n'écrit jamais leurs valeurs : l'app dessine les mesures réelles. Une mesure sans donnée n'est pas dessinée. Les valeurs sont figées dans le message.

Autres voies écartées : l'appel d'outils natif (différent selon les quatre fournisseurs, et le serveur devrait changer) ; du HTML ou une image écrits par l'IA (chiffres inventés possibles, style et accessibilité perdus).

## Outils

| Balise | Affiche |
|---|---|
| `{"type":"trend","metrics":["recovery"],"days":7}` | Courbe ou barres, 1 ou 2 mesures sur les mêmes jours ; 7, 14 ou 30 jours |
| `{"type":"figures","metrics":["recovery","sleep"]}` | 1 à 4 chiffres du jour, avec barre et état |
| `{"type":"macros"}` | Mangé aujourd'hui contre l'objectif |
| `{"type":"plan","title":"Séance du jour","steps":[{"label":"Échauffement","detail":"10 min, tranquille"}]}` | 2 à 6 étapes ; le seul contenu écrit par l'IA |

- Mesures : `CoachMetric` (valeurs brutes dans `CoachVisual.swift`).
- 2 visuels au plus par réponse. Une balise inconnue, incomplète ou sans donnée est retirée sans trace. `days` hors liste : la valeur permise la plus proche. Dans `trend`, il faut au moins 2 jours mesurés par mesure ; une mesure qui ne les a pas est retirée.
- `title` : 60 caractères au plus ; `label` : 40 ; `detail` : 80.
- Le prompt donne la liste des mesures dessinables avec leur nombre de jours, calculée depuis `CoachVisualData`. Une liste vide ne laisse que `plan`.

## Texte

- Première ligne : la réponse, 12 mots au plus, sans titre ni `#`.
- Avec un visuel, une seule phrase courte ensuite ; sans visuel, 2. Pas de puces. 35 mots en tout, 120 si l'athlète demande des détails.
- Ne pas répéter les chiffres que le visuel montre. Pas de jargon (ACWR, z-score, ln(rMSSD), CV) sauf si l'athlète emploie le mot.
- Ces règles sont à la fin des instructions, après les mesures, et ne sont jamais coupées. Elles valent sans compte nutrition.

## Moteur local

Mêmes règles : une réponse, un ou deux visuels, deux phrases au plus. L'explication « ton serveur n'a pas répondu » passe après la réponse.

## À l'écran

Ordre d'un message : première ligne en `title3` semi-gras, visuels, reste du texte, propositions, heure et modèle. Un ancien message sans visuel garde l'affichage actuel. Les visuels reprennent `TrendChart`, `CoachMeasureRow`, `NotchBar`, `RangeBar` et les couleurs de `NoopTheme`. Un visuel est lisible par VoiceOver, à la plus grande taille de texte et dans les quatre apparences.
