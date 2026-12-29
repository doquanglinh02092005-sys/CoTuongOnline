using CoTuong.Logic.Tests;

var t = new TestRunner();
ChessTests.Run(t);
ChatTests.Run(t);
AccountTests.Run(t);
ProfileTests.Run(t);
RoomTests.Run(t);
MatchTests.Run(t);
RoomChatTests.Run(t);
CallTests.Run(t);
BotTests.Run(t);
return t.Report();
