-- ModuleScript: ReplicatedStorage > CommsConfig
-- Radio di squadra: ogni trasmissione aumenta l'"esposizione" del segnale del team.
-- Se l'esposizione arriva al massimo, la posizione di chi ha trasmesso viene rivelata ai nemici.

local CommsConfig = {}

CommsConfig.MaxExposure = 100
CommsConfig.WarnThreshold = 60 -- da qui la barra avvisa del rischio
CommsConfig.TraceThreshold = 100 -- a questo livello il segnale viene intercettato
CommsConfig.PostTraceExposure = 45 -- esposizione dopo l'intercettazione
CommsConfig.TraceCooldown = 20 -- secondi minimi tra due intercettazioni dello stesso team
CommsConfig.TraceInaccuracy = 20 -- stud di errore sulla posizione rivelata

CommsConfig.TextBaseCost = 10 -- costo di un messaggio scritto...
CommsConfig.TextCostPerChar = 0.25 -- ...più questo per ogni carattere
CommsConfig.QuickCost = 7 -- costo di una chiamata rapida

CommsConfig.DecayDelay = 3 -- secondi di silenzio prima che l'esposizione cali
CommsConfig.DecayPerSecond = 5

CommsConfig.MaxMessageLength = 80
CommsConfig.MessageCooldown = 0.6 -- secondi minimi tra due messaggi dello stesso giocatore

-- Chiamate rapide sui tasti F1..F4 (i testi sono in Strings: "comms.quick.<id>")
CommsConfig.QuickCalls = { "enemy", "help", "moving", "hold" }

return CommsConfig
