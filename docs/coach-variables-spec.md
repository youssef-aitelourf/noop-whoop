# Spécification Technique — Télémétrie Physiologique & IA Coach (`CoachTelemetryContext`)

> **Public cible :** AI Engineer / LLM Pipeline Architect  
> **Module source :** `NoopCore` (`CoachTelemetryBuilder.swift`, `NoopCoachService.swift`, `WhoopModels.swift`)  
> **Format de sortie :** JSON ISO-8601 (`CoachTelemetryBuilder.prettyJSON(_:)`) + prompt système structuré en français

---

## 1. Vue d'ensemble du pipeline

Le moteur **Noop Performance Coach** transforme un `DashboardSnapshot` (issus de la montre WHOOP 4.0 via BLE direct, API WHOOP v2 ou simulateur physiologique) et la mémoire long terme de l'athlète (`[CoachMemoryItem]`) en un vecteur de télémétrie scientifique **`CoachTelemetryContext`**.

**Données réelles seulement (« Mes données ») :** une valeur inconnue est absente du JSON, jamais 0 ni une moyenne par défaut. Le prompt est alors écrit ligne par ligne avec la source de chaque mesure (`CoachRealData.swift`) et dit que le reste est inconnu ; le moteur local fait de même. La recovery et le strain viennent seulement de WHOOP. Les valeurs d'exemple ne sont envoyées qu'avec la source « Exemples ».

Ce contexte répond à deux usages :
1. **Injection déterministe dans le System Prompt** de `NoopCoachService` (OpenRouter, Gemini, Anthropic, OpenAI et moteur local).
2. **Export JSON normalisé** via `CoachTelemetryBuilder.prettyJSON(context)` pour alimenter un pipeline LLM externe, un agent RAG, du fine-tuning ou une évaluation automatisée (*evals*).

---

## 2. Dictionnaire complet des variables (`CoachTelemetryContext`)

### 2.1 Métadonnées

| Variable | Type / Unité | Description |
| :--- | :--- | :--- |
| `generatedAt` | `String` (ISO-8601) | Horodatage UTC de génération du vecteur |
| `selectedDate` | `String` (`YYYY-MM-DD`) | Date cible de l'analyse (fin des fenêtres glissantes 7j / 28j) |
| `dataMode` | `DataMode` (`bluetooth` \| `synthetic` \| `live` \| `phone`) | Origine des données WHOOP ; `phone` = aucune |
| `appleHealth` | `PhoneHealthDay?` | Ce qu'Apple Santé ajoute au jour choisi : sommeil (minutes, stades), FC au repos, `hrvSdnn`, SpO2, respiration, température au poignet, énergie. Un champ donné par WHOOP ce jour-là n'est pas répété. La VFC SDNN ne se compare jamais au rMSSD |

`recoveryZone`, `strainTargetMin`/`Max`, `acuteLoad7d`, `chronicLoad28d`, `acwr`, `monotonyIndex7d`, `workoutsLast7dCount`, `zoneDistribution7d` et `illnessRiskLevel` sont optionnels : absents sans les mesures qui les fondent. Les charges ne comptent que les jours avec un strain mesuré.

---

### 2.2 Système Nerveux Autonome (Méthodologie Plews & Buchheit)

Les données de VFC/HRV (rMSSD) suivent une distribution log-normale ; la transformation logarithmique `ln(rMSSD)` stabilise la variance et permet le calcul de z-scores robustes et du coefficient de variation hebdomadaire (marqueur clé de maladaptation de Plews / Altini).

| Variable | Unité | Formule exacte | Base scientifique | Plage normale / Seuils d'alerte |
| :--- | :--- | :--- | :--- | :--- |
| `recoveryScore` | `%` (1–99) | Score de récupération WHOOP du jour | WHOOP Recovery | Vert `>= 67%` \| Jaune `34–66%` \| Rouge `<= 33%` |
| `recoveryZone` | `green` \| `yellow` \| `red` | Catégorie dérivée de `recoveryScore` | WHOOP Zones | `red` = repos actif prioritaire |
| `hrvRmssdTodayMs` | `ms` | `hrv_rmssd_milli` du cycle sélectionné | RMSSD nocturne | Individuelle (typ. `35–130 ms`) |
| `lnRmssdToday` | `ln(ms)` | $\ln(\text{HRV}_{\text{jour}})$ si $\text{HRV} > 0$ | Plews & Buchheit (2013) | Individuelle (~`3.5–4.9`) |
| `lnRmssd7dAvg` | `ln(ms)` | $\frac{1}{N}\sum_{7\text{j}} \ln(\text{HRV}_i)$ | Rolling 7j parasympathique | Tendance > baseline 28j = surcompensation |
| `lnRmssd28dBaseline` | `ln(ms)` | $\frac{1}{N}\sum_{28\text{j}} \ln(\text{HRV}_i)$ | Baseline chronique 28j | Référence individuelle |
| `hrvZScore` | $\sigma$ (sans unité) | $\frac{\ln(\text{HRV}_{\text{jour}}) - \mu_{28\text{j}}(\ln\text{HRV})}{\max(0.05,\ \sigma_{28\text{j}}(\ln\text{HRV}))}$ | SWC / Z-score autonome | Normal `[-1.0, +1.0]` \| Alerte `<= -1.5` |
| `hrvCV7dPct` | `%` | $\frac{\sigma_{7\text{j}}(\ln\text{HRV})}{\mu_{7\text{j}}(\ln\text{HRV})} \times 100$ | Plews / Altini (maladaptation) | Stable `< 6–8%` \| Rising `> 8%` = stress/maladaptation |
| `rhrTodayBpm` | `bpm` | `resting_heart_rate` du jour | Tonus vagal & charge | Individuelle (typ. `42–65 bpm`) |
| `rhr28dBaselineBpm` | `bpm` | $\mu_{28\text{j}}(\text{RHR})$ | Baseline cardiaque repos | Référence individuelle |
| `rhrZScore` | $\sigma$ (sans unité) | $\frac{\text{RHR}_{\text{jour}} - \mu_{28\text{j}}(\text{RHR})}{\max(1.0,\ \sigma_{28\text{j}}(\text{RHR}))}$ | Écart normalisé RHR | Normal `[-1.0, +1.0]` \| Alerte `>= +1.5` |

---

### 2.3 Charge d'Entraînement & Adaptation (Gabbett, Foster & Seiler)

| Variable | Unité | Formule exacte | Base scientifique | Plage normale / Seuils d'alerte |
| :--- | :--- | :--- | :--- | :--- |
| `strainToday` | `0–21` | `cycle.score.strain` du jour | Borg / WHOOP Strain | Comparé à `[strainTargetMin, strainTargetMax]` |
| `strainTargetMin` / `Max` | `0–21` | Fenêtre cible selon `recoveryScore` | Guidance adaptative | Vert `13.5–19.5` \| Jaune `7.5–13.5` \| Rouge `0–7.5` |
| `acuteLoad7d` | Strain/j | $\mu_{7\text{j}}(\text{Strain})$ sur la fenêtre se terminant à `selectedDate` | Gabbett (2016) | Charge aiguë courante |
| `chronicLoad28d` | Strain/j | $\mu_{28\text{j}}(\text{Strain})$ sur 28j se terminant à `selectedDate` | Gabbett (2016) | Capacité de tolérance chronique |
| `acwr` | Ratio | $\text{chronicLoad28d} > 0.1 \ ? \ \frac{\text{acuteLoad7d}}{\text{chronicLoad28d}} : 1.0$ | Gabbett ACWR | **Sweet spot `0.8–1.3`** \| Sous-charge `< 0.8` \| **Risque blessure/surmenage `> 1.5`** |
| `monotonyIndex7d` | Ratio | $\frac{\mu_{7\text{j}}(\text{Strain})}{\max(0.5,\ \sigma_{7\text{j}}(\text{Strain}))}$ | Foster (1998) Monotony | Sain `< 1.5` \| **Risque monotonie `> 2.0`** |
| `workoutsLast7dCount` | `Int` | Nombre total de séances sur la fenêtre 7j | Volume hebdomadaire | Typ. `3–7` séances |
| `zoneDistribution7d.z1Minutes`..`z5Minutes` | `min` | Somme de `zone_one_milli`..`zone_five_milli` sur 7j | Zones FC WHOOP | Volume absolu par zone d'intensité |
| `zoneDistribution7d.polarizedLowIntensityPct` | `%` | $\frac{\sum \text{Z1} + \sum \text{Z2}}{\sum_{k=1}^{5} \text{Z}k} \times 100$ | Seiler Polarized 80/20 | **Cible polarisée ~`75–85%`** en Z1+Z2 |

---

### 2.4 Architecture du Sommeil & Rythme Circadien

| Variable | Unité | Formule exacte | Base scientifique | Plage normale / Seuils d'alerte |
| :--- | :--- | :--- | :--- | :--- |
| `sleepDurationHours` | `h` | `sleepDurationMilli / 3_600_000` | Durée effective de sommeil | Cible `>= 7.5 h` |
| `sleepNeedHours` | `h` | `sleepNeededMilli / 3_600_000` | Besoin dynamique WHOOP | Base + dette + strain - siestes |
| `sleepDebtHours` | `h` | `sleepDebtMilli / 3_600_000` | Dette cumulée | Optimal `< 0.5 h` \| Alerte `> 1.5 h` |
| `sleepEfficiencyPct` | `%` | `sleep_efficiency_percentage` | Efficacité au lit | Optimal `>= 88%` \| Bas `< 82%` |
| `swsDeepPct` | `%` | $\frac{\text{SWS}_{\text{milli}}}{\text{totalAsleepMilli}} \times 100$ | Récupération somatique / GH | **Cible `15–22%`** |
| `remPct` | `%` | $\frac{\text{REM}_{\text{milli}}}{\text{totalAsleepMilli}} \times 100$ | Consolidation neurale / cognitive | **Cible `20–25%`** |
| `sleepConsistencyPct` | `%` | `sleep_consistency_percentage` | Régularité horaire | Optimal `>= 80%` |
| `circadianMidpointDriftMin` | `min` | Écart-type circulaire (modulo 24h) du point médian $\text{start} + \frac{\text{end}-\text{start}}{2}$ sur 7 nuits | Social Jetlag (Roenneberg) | Optimal `< 30 min` \| **Dérive élevée `> 60 min`** |
| `disturbancesPerHour` | `/h` | `disturbance_count / sleepDurationHours` | Fragmentation du sommeil | Optimal `< 1.0/h` \| Élevé `> 2.0/h` |

---

### 2.5 Détection Précoce Maladie & Stress Biométrique

Le détecteur multi-marqueurs croise 5 signaux physiologiques nocturnes par rapport à la baseline individuelle :

| Variable / Critère | Unité | Formule / Règle | Seuil de déclenchement |
| :--- | :--- | :--- | :--- |
| `skinTempCelsius` | `°C` | Température cutanée nocturne | ~`33.0–34.2 °C` |
| `skinTempDeltaC` | `°C` | $\text{Temp}_{\text{jour}} - \mu_{\text{base}}(\text{Temp})$ | **Trigger si `>= +0.5 °C`** |
| `respiratoryRateRpm` | `rpm` | Fréquence respiratoire nocturne | ~`13–17 rpm` |
| `respiratoryRateDeltaRpm` | `rpm` | $\text{Resp}_{\text{jour}} - \mu_{\text{base}}(\text{Resp})$ | **Trigger si `>= +1.5 rpm`** |
| `spo2Pct` | `%` | Saturation pulsée en oxygène | **Trigger si `< 95.0%`** |
| `rhrZScore` | $\sigma$ | Voir § 2.2 | **Trigger si `>= +1.5`** |
| `hrvZScore` | $\sigma$ | Voir § 2.2 | **Trigger si `<= -1.5`** |
| `illnessRiskLevel` | `low` \| `moderate` \| `elevated` | `0` trigger → `low` ; `1` trigger → `moderate` ; `>= 2` triggers → `elevated` | `moderate` = vigilance ; `elevated` = repos obligatoire |
| `illnessTriggers` | `[String]` | Libellés explicites des marqueurs déclenchés | Ex: `"Température cutanée +0.6°C vs base"` |

---

### 2.6 Corrélations Comportementales & Mémoire Long Terme

| Variable | Type | Description |
| :--- | :--- | :--- |
| `topPositiveHabits` | `[String]` | Top 3 des habitudes à impact Recovery positif (`"Magnésium (+6% Recovery, +5 ms VFC)"`) |
| `topNegativeHabits` | `[String]` | Top 3 des habitudes à impact Recovery négatif |
| `athleteMemory` | `[CoachMemoryItem]` | Faits persistants (`goal`, `injury`, `preference`, `physiology`, `note`) injectés dans chaque appel LLM |

---

## 3. Exemple de Payload JSON (`CoachTelemetryBuilder.prettyJSON`)

```json
{
  "acwr" : 1.18,
  "acuteLoad7d" : 14.2,
  "athleteMemory" : [
    {
      "category" : "goal",
      "content" : "Semi-marathon sous 1h25 en mars",
      "createdAt" : "2026-12-15T20:00:00Z",
      "id" : "mem-goal-1"
    },
    {
      "category" : "injury",
      "content" : "Sensibilité tendon d'Achille gauche sur séances VMA",
      "createdAt" : "2026-12-15T20:00:00Z",
      "id" : "mem-injury-1"
    }
  ],
  "chronicLoad28d" : 12.03,
  "circadianMidpointDriftMin" : 18.4,
  "dataMode" : "live",
  "disturbancesPerHour" : 0.78,
  "generatedAt" : "2026-12-15T20:10:00Z",
  "hrvCV7dPct" : 5.4,
  "hrvRmssdTodayMs" : 84.2,
  "hrvZScore" : 0.42,
  "illnessRiskLevel" : "low",
  "illnessTriggers" : [

  ],
  "lnRmssd7dAvg" : 4.39,
  "lnRmssd28dBaseline" : 4.35,
  "lnRmssdToday" : 4.43,
  "monotonyIndex7d" : 1.62,
  "recoveryScore" : 79,
  "recoveryZone" : "green",
  "remPct" : 22.8,
  "respiratoryRateDeltaRpm" : 0.1,
  "respiratoryRateRpm" : 14.4,
  "rhr28dBaselineBpm" : 50.2,
  "rhrTodayBpm" : 49,
  "rhrZScore" : -0.55,
  "selectedDate" : "2026-12-15",
  "skinTempCelsius" : 33.42,
  "skinTempDeltaC" : 0.04,
  "sleepConsistencyPct" : 87,
  "sleepDebtHours" : 0.4,
  "sleepDurationHours" : 7.65,
  "sleepEfficiencyPct" : 92.4,
  "sleepNeedHours" : 8.05,
  "spo2Pct" : 97.8,
  "strainTargetMax" : 17,
  "strainTargetMin" : 13.5,
  "strainToday" : 13.9,
  "swsDeepPct" : 19.6,
  "topNegativeHabits" : [
    "Alcool (-14% Recovery, -11 ms VFC)",
    "Repas tardif (-6% Recovery, -4 ms VFC)"
  ],
  "topPositiveHabits" : [
    "Magnésium (+6% Recovery, +5 ms VFC)",
    "Hydratation optimale (+4% Recovery, +3 ms VFC)"
  ],
  "workoutsLast7dCount" : 5,
  "zoneDistribution7d" : {
    "polarizedLowIntensityPct" : 79.2,
    "z1Minutes" : 95,
    "z2Minutes" : 190,
    "z3Minutes" : 35,
    "z4Minutes" : 32,
    "z5Minutes" : 8
  }
}
```

---

## 4. Intégration LLM & Prompt Engineering (OpenRouter, Gemini, Custom Infra)

### 4.1 Routage OpenRouter dans `NoopCoachService`

- **Auto-détection de clé :** tout préfixe `sk-or-v1-` ou `sk-or-` est résolu en `.openrouter` (avant `sk-` réservé à OpenAI).
- **Variable d'environnement :** `OPENROUTER_API_KEY` supportée dans `.env` (`NoopCoachService.loadDotEnvIfPresent`) et `resolveEnvironmentApiKey`.
- **Modèle par défaut :** `NoopCoachService.defaultOpenRouterModel = "google/gemini-2.5-flash"`.
- **Endpoint & Headers :**
  - `POST https://openrouter.ai/api/v1/chat/completions`
  - `Authorization: Bearer <OPENROUTER_API_KEY>`
  - `HTTP-Referer: https://github.com/youssef-aitelourf/noop-whoop`
  - `X-Title: Performance Coach`
  - Corps JSON compatible OpenAI Chat Completions (`model`, `messages`).

### 4.2 Brancher une infrastructure LLM custom ou évaluer des prompts

1. **Générer le contexte JSON hors-app :**
   ```swift
   let context = CoachTelemetryBuilder.build(
       snapshot: snapshot,
       selectedDate: selectedDate,
       athleteMemory: athleteMemory
   )
   let jsonPayload = CoachTelemetryBuilder.prettyJSON(context)
   ```
2. **Passer un `URLSession` personnalisé (proxy, passerelle VPC, LiteLLM, mock) :**
   ```swift
   let coach = NoopCoachService(session: customSession)
   let reply = await coach.reply(
       userMessage: question,
       history: history,
       snapshot: snapshot,
       selectedDate: selectedDate,
       apiKey: apiKey,
       provider: .openrouter,
       customModel: "anthropic/claude-sonnet-4",
       athleteMemory: athleteMemory
   )
   ```
3. **Bonnes pratiques de Prompt Engineering :**
   - **Hiérarchie de décision :** en cas de `illnessRiskLevel == .elevated`, imposer au modèle de primer la sécurité biologique (repos / hydratation) sur les objectifs de performance ou de Strain cible.
   - **Couplage ACWR × HRV CV :**
     - `acwr > 1.5` **ET** `hrvCV7dPct > 8%` → prescrire un *deload* immédiat (48–72h à basse intensité Z1–Z2).
     - `acwr` dans `0.8–1.3` **ET** `hrvZScore >= 0` → autoriser les séances clés haute intensité (Z4–Z5) dans la limite des blessures connues (`athleteMemory`).
   - **Polarisation 80/20 :** si `polarizedLowIntensityPct < 70%`, recommander de recentrer les séances suivantes en Zone 2 pour éviter la zone grise (Z3 chronique).
   - **Ancrage factuel :** exiger du LLM qu'il cite explicitement au moins 3 métriques chiffrées du contexte dans chaque réponse et tienne compte des contraintes `injury` / `goal` de `athleteMemory`.
