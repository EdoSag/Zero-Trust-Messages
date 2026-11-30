import 'package:flutter/material.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

/// Messages in the suite. The pinned core's `ZtSuite` list doesn't have it
/// yet (it joins in the core release after 1.0.1), so it is spelled out
/// here with the same values.
const ZtSuiteApp messagesSuiteApp = ZtSuiteApp(
  appId: 'messages',
  name: 'Messages',
  tagline: 'Texts and private chat',
  icon: Icons.chat_bubble_outline,
  accent: Color(0xFF22C55E), // green
  androidPackage: 'dev.sagron.zerotrustmessages',
);

const ZtAppConfig messagesAppConfig = ZtAppConfig(
  appId: 'messages',
  displayName: 'Zero-Trust Messages',
  accent: Color(0xFF22C55E),
);
