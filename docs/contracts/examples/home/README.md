# Home examples

One answer of `GET /users/me/home` for each state of the
[approved sample](../../../engineering/design/home-dashboard-sample.html), with its numbers.
The moment is Thursday 7 January 2027, 18:00 in Cairo. Names are invented.

The Go contract test checks them against the server's types, and the tests of both apps read
them, so that all three agree. For a person with both roles the app chooses the side, so one
file serves both.

After a change, run `dart run tool/home_examples.dart` in `mobile/`: tests on a device cannot
read these files, so it copies them into `mobile/test/helpers/home_examples.dart`.
