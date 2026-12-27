# What BBCGameKit/Web/web.sh needs to know about this game.
NAME=Frak
ART=(Art SpriteBankData TroggClimbData)   # the source files that draw the artwork, besides Atlas.swift
USES=(TroggClimbData)                     # of those, the ones the game itself reads: how many frames the climb has
PORT=8132                                 # where ./web.sh serve puts it on this Mac
