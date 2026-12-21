import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/circles/presentation/settle_circles_screen.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_confirm_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';

/// Choose, settle the owned circles, and confirm.
GoRoute accountClosureRoute() => GoRoute(
      path: accountClosurePath,
      builder: (_, __) => const AccountClosureScreen(),
      routes: [
        for (final kind in AccountClosureKind.values) ...[
          GoRoute(
            path: kind.name,
            builder: (_, __) => AccountClosureConfirmScreen(kind: kind),
          ),
          GoRoute(
            path: '${kind.name}/circles',
            builder: (_, __) => SettleCirclesScreen(kind: kind),
          ),
        ],
      ],
    );
