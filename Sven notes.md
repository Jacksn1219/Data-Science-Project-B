Tennis dataset:
What we want to do: predict the winner of a certain match
Create a model that uses:
- ranking
- surface type
- age
- momentum
    - how the player played the past 5-10 matches
- Fatigue
    - see how long the past matches were and if player has lost matches in the past because of being under a lot of stress/fatigue
- win at service or receiving
    - look at which side the player is more comfortable at
- place
    - home ground, capacity (more nervous)
- injury/absence ?

Features we have to engineer:
- momentum:
    - look at the last +-10 matches and create a percentage
    - isolate the tournament matches and how the player is performing
- fatigue
    - look at length of past matches (and check how player played in the past after certain length matches)

Features from enrichment
- injuries
    - check for absence and possibly find a dataset of fitness
