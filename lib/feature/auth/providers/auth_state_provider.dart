import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noema/core/database/database.dart'
    show ColorThemeData, TypographyThemeData;
import 'package:noema/core/database/database_provider.dart';
import 'package:noema/core/design/theme/color_theme_dao.dart';
import 'package:noema/core/design/theme/theme_defaults.dart';
import 'package:noema/core/design/theme/typography_theme_dao.dart';
import 'package:noema/core/device_fingerprint.dart';
import 'package:noema/core/network/api_client.dart';
import 'package:noema/core/network/connetction_checker.dart';
import 'package:noema/feature/config/data/config_dao.dart';
import 'package:noema/feature/config/data/user_preferences_api.dart';
import 'package:noema/feature/config/data/user_dao.dart';
import 'package:noema/feature/config/providers/preference_storage_provider.dart';
import 'package:noema/feature/config/providers/user_provider.dart';
import 'package:noema/feature/auth/services/login_service.dart';

final authStateProvider = FutureProvider<bool>((ref) async {
  final storage = ref.read(secureSorageProvider);
  final apiClient = ref.read(apiClientProvider);
  clearApiAccessToken(apiClient);
  final db = ref.read(appDatabaseProvider);
  final userDao = AppUserDao(db);
  final token = await storage.read(key: 'access_token');
  final storedOwnerId = await storage.read(key: 'access_token_remote_owner_id');
  final legacyOwnerId = storedOwnerId == null
      ? await storage.read(key: 'access_token_remote_onwer_id')
      : null;
  final tokenOwnerId = storedOwnerId ?? legacyOwnerId;

  if (token == null || token.isEmpty) {
    await userDao.deactivateAllUsers();
    return false;
  }
  if (tokenOwnerId == null || tokenOwnerId.isEmpty) {
    await userDao.deactivateAllUsers();
    return false;
  }

  setApiAccessToken(apiClient, token);
  if (storedOwnerId == null) {
    unawaited(
      storage
          .write(key: 'access_token_remote_owner_id', value: tokenOwnerId)
          .catchError((Object error, StackTrace stackTrace) {
            debugPrint(
              'Falha ao atualizar o identificador local da conta: $error',
            );
            debugPrintStack(stackTrace: stackTrace);
          }),
    );
  }

  final isConnected = ref.read(serverConnectionChecker).value ?? false;
  var localUser = await userDao.getUserByRemoteId(id: tokenOwnerId);

  if (localUser == null) {
    try {
      final response = await ref
          .read(userApiProvider)
          .currentUserApiV1UserGetGet()
          .timeout(const Duration(seconds: 5));
      final remoteUser = response.data;
      if (remoteUser == null || remoteUser.id != tokenOwnerId) {
        await userDao.deactivateAllUsers();
        return false;
      }
      await userDao.insertUser(
        remoteId: remoteUser.id,
        userName: remoteUser.userName,
        displayName: remoteUser.userDisplayName,
        primaryEmail: remoteUser.primaryEmail,
        isActive: false,
      );
      localUser = await userDao.getUserByRemoteId(id: tokenOwnerId);
      if (localUser == null) {
        throw StateError('Não foi possível recuperar o usuário local criado.');
      }
    } catch (error, stackTrace) {
      await userDao.deactivateAllUsers();
      debugPrint('Falha ao preparar usuário local: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  await userDao.activateUser(id: localUser.id);
  await _ensureUserConfig(ref: ref, userId: localUser.id);
  if (isConnected) {
    unawaited(
      _refreshRemoteAccountData(
        ref: ref,
        storage: storage,
        userDao: userDao,
        userId: localUser.id,
        remoteId: tokenOwnerId,
        sessionToken: token,
      ),
    );
  }
  return true;
});

Future<void> _refreshRemoteAccountData({
  required Ref ref,
  required FlutterSecureStorage storage,
  required AppUserDao userDao,
  required String userId,
  required String remoteId,
  required String sessionToken,
}) async {
  try {
    final response = await ref
        .read(userApiProvider)
        .currentUserApiV1UserGetGet()
        .timeout(const Duration(seconds: 5));
    if (!await _isCurrentSession(storage, sessionToken) ||
        (await userDao.getActiveUser())?.id != userId) {
      return;
    }
    final remoteUser = response.data;
    if (remoteUser != null) {
      if (remoteUser.id != remoteId) {
        await userDao.updateUser(id: userId, isActive: false);
        if (!await _isCurrentSession(storage, sessionToken)) return;
        await storage.delete(key: 'access_token');
        await storage.delete(key: 'access_token_remote_owner_id');
        await storage.delete(key: 'access_token_remote_onwer_id');
        clearApiAccessToken(ref.read(apiClientProvider));
        ref.invalidate(authStateProvider);
        return;
      }
      await userDao.updateUser(
        id: userId,
        remoteId: remoteUser.id,
        userName: remoteUser.userName,
        displayName: remoteUser.userDisplayName,
        primaryEmail: remoteUser.primaryEmail,
      );
      ref.invalidate(userProvider);
    }
  } catch (error, stackTrace) {
    debugPrint('Falha ao atualizar o perfil local: $error');
    debugPrintStack(stackTrace: stackTrace);
  }

  try {
    final db = ref.read(appDatabaseProvider);
    final configDao = ConfigDao(db);
    final remotePreferences = await UserPreferencesApi(
      ref.read(apiClientProvider),
    ).getPreferences().timeout(const Duration(seconds: 5));
    if (!await _isCurrentSession(storage, sessionToken)) return;
    final preferencesUpdated = await db.transaction(() async {
      if ((await userDao.getActiveUser())?.id != userId) return false;
      final currentConfig = await configDao.getConfigByUser(userId: userId);
      if (currentConfig == null) return false;
      await configDao.updateConfig(
        id: currentConfig.id,
        preferences: mergeRemoteConfigPreferences(
          remotePreferences: remotePreferences,
          localPreferences: currentConfig.preferences,
        ),
      );
      return true;
    });
    if (preferencesUpdated) {
      ref.read(configPreferencesRefreshProvider.notifier).refresh();
    }
  } catch (error, stackTrace) {
    debugPrint('Falha ao atualizar a configuração local: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
}

Future<bool> _isCurrentSession(
  FlutterSecureStorage storage,
  String sessionToken,
) async {
  return await storage.read(key: 'access_token') == sessionToken;
}

Future<void> _ensureUserConfig({
  required Ref ref,
  required String userId,
}) async {
  final db = ref.read(appDatabaseProvider);
  final configDao = ConfigDao(db);
  final colorDao = ColorThemeDao(db);
  final typographyDao = TypographyThemeDao(db);
  final colorTheme =
      await colorDao.getColorThemeByName(name: 'Default', userId: userId) ??
      await _createDefaultColorTheme(colorDao, userId);
  final typographyTheme =
      await typographyDao.getTypographyThemeByName(
        name: 'Default',
        userId: userId,
      ) ??
      await _createDefaultTypographyTheme(typographyDao, userId);

  if (!colorTheme.systemDefault) {
    final overrides = _decodeThemeOverrides(colorTheme.overridesJson)
      ..['__brightness'] = 'dark';
    await colorDao.updateColorTheme(
      id: colorTheme.id,
      seedColor:
          AppThemeDefaults.isUntouchedLegacyDefault(
            name: colorTheme.name,
            seedColor: colorTheme.seedColor,
            overridesJson: colorTheme.overridesJson,
          )
          ? AppThemeDefaults.seedColor
          : null,
      overridesJson: jsonEncode(overrides),
      systemDefault: true,
    );
  }
  if (!typographyTheme.systemDefault) {
    await typographyDao.updateTypographyTheme(
      id: typographyTheme.id,
      systemDefault: true,
    );
  }

  final config = await configDao.getConfigByUser(userId: userId);
  if (config == null) {
    await configDao.insertConfig(
      userId: userId,
      colorThemeId: colorTheme.id,
      typographyThemeId: typographyTheme.id,
      preferences: '{}',
      deviceFingerprint: await DeviceFingerprint.get(),
    );
    return;
  }

  final selectedColor = await colorDao.getColorTheme(id: config.colorThemeId);
  final selectedTypography = await typographyDao.getTypographyTheme(
    id: config.typographyThemeId,
  );
  final colorBelongsToUser = selectedColor?.userId == userId;
  final typographyBelongsToUser = selectedTypography?.userId == userId;
  if (!colorBelongsToUser || !typographyBelongsToUser) {
    await configDao.updateConfig(
      id: config.id,
      userId: userId,
      colorThemeId: colorBelongsToUser ? config.colorThemeId : colorTheme.id,
      typographyThemeId: typographyBelongsToUser
          ? config.typographyThemeId
          : typographyTheme.id,
    );
  }
}

Future<ColorThemeData> _createDefaultColorTheme(
  ColorThemeDao dao,
  String userId,
) async {
  final id = await dao.insertColorTheme(
    userId: userId,
    name: 'Default',
    seedColor: AppThemeDefaults.seedColor,
    overridesJson: jsonEncode({'__brightness': 'dark'}),
    systemDefault: true,
  );
  final theme = await dao.getColorTheme(id: id);
  if (theme == null) {
    throw StateError('Não foi possível criar o tema de cores padrão.');
  }
  return theme;
}

Future<TypographyThemeData> _createDefaultTypographyTheme(
  TypographyThemeDao dao,
  String userId,
) async {
  final id = await dao.insertTypographyTheme(
    userId: userId,
    name: 'Default',
    fontScale: 100,
    systemDefault: true,
  );
  final theme = await dao.getTypographyTheme(id: id);
  if (theme == null) {
    throw StateError('Não foi possível criar o tema de tipografia padrão.');
  }
  return theme;
}

Map<String, dynamic> _decodeThemeOverrides(String? json) {
  if (json == null || json.trim().isEmpty) return {};
  try {
    final decoded = jsonDecode(json);
    if (decoded is Map<String, dynamic>) return Map.of(decoded);
  } on FormatException {
    return {};
  }
  return {};
}
