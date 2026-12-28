import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';

class GuidelinesScreen extends StatelessWidget {
  const GuidelinesScreen({super.key});

  static const _sections = [
    ('Treat people as people', 'Disagree with ideas. Do not harass, threaten, demean or pursue anyone, and do not encourage others to.'),
    ('No hate', 'Content that attacks people for who they are is removed. This includes civilization names, emblems and declarations.'),
    ('Keep it suitable', 'No sexual content, no graphic violence, and nothing that sexualises or endangers minors. The last is reported to the authorities.'),
    ('Be who you say you are', 'Do not impersonate another person, civilization or epoch itself. One person, one civilization.'),
    ('Play fairly', 'Do not automate play, exploit faults or run several accounts for advantage. Credits are fictional and cannot be bought, sold or redeemed.'),
    ('Protect privacy', 'Do not post anyone\u2019s personal information, including your own address or contact details.'),
    ('What happens next', 'Report anything that breaks these rules, and block anyone you would rather not see. Posts may be hidden while a moderator reviews them. Serious or repeated breaches lead to suspension.'),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: ListView(padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl), children: [
          ContentWidth(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Community guidelines', style: Type.display),
              for (final (t, b) in _sections) ...[
                const SizedBox(height: Space.xl),
                Text(t, style: Type.heading),
                const SizedBox(height: Space.xs),
                Text(b, style: Type.body.copyWith(color: Tone.textSoft)),
              ],
            ]),
          ),
        ]),
      );
}
