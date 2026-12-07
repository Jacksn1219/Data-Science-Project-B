I do want to note that we dont have 2024 data for the doubles.

Beside this I believe the doubles have a lot of missing values. We sould take not using the double_* match files into consideration scince this for now will only complicate things. Both because of the missing values and the complexity of 4 players. Or at least thats what I think the Doubles mean.

Things that I noticed:
1. match_num seems to count down from 300.
2. I already have a missing value in the winner_seed. I wonder what this value represents.
3. winner_entry is empty at all items.
4. winner_ht is height
5. winner_ioc seems to do with country of origin maybe? Not sure
6. winner_age is a float. Unusual
7. loser_seed and loser_entry have a lot of missing values in the head.
8. the score field seems to follow a custom format where a ' ' is a delimiter between two match scores. Not sure how the point system works.
9. best_of is all three which would ecplain the format of score with 2 items seperated by the space.
10. round is weird, F, SF or QF? What do these mean.
11. We have minutes, but only one. Is this the time of all 2 played games? We should investigate whether the amount of scores (aka games till best of three) influences this. This could be usefull for feature enginering things like average match times or something later.
12. We have a lot of w_* columns. I expect these to point out some form of point score method but Iam unfamiliar with the terms. Could also be usefull for determaning a  players strenghts and weeknesses when feature enginering. Although some have a lot higher value than others, so its safe to assume there is a diffrence in its meanings.
13. Same as 12. but with l_*
14. Then we finish with winner- and loser rank and rank points. I dont know how these are determined but might also be usefull for feature enginering in correlation with Elo? I dont know what Elo is though, I heard it from someone else. These are weirdly also all float values.
15. There are several correlations with other tables such as winner- and loser-id susspected to the player file. And tourney_id and match_num. These are not stated in a seperate table.