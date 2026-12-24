import 'dart:io';

import 'package:dio/dio.dart';
import 'package:yaml/yaml.dart';

const _baseUrl = 'https://api.example/api/v1';

/// Keeps every request instead of sending it. A path that ends with a key of
/// [answers] gets that answer, and every other request fails.
class RecordingDio with DioMixin implements Dio {
  RecordingDio() {
    options = BaseOptions(baseUrl: _baseUrl);
  }

  final requests = <RequestOptions>[];
  final answers = <String, Map<String, dynamic>>{};

  /// The app's own lines that sent the requests, as `lib/file.dart:line`.
  final callSites = <String>{};

  @override
  Future<Response<T>> request<T>(
    String url, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Options? options,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) async {
    final caller = RegExp(r'package:halaqaty_mobile/(\S+?\.dart:\d+)')
        .firstMatch('${StackTrace.current}')!;
    callSites.add('lib/${caller.group(1)}');
    final request = (options ?? Options()).compose(
      this.options,
      url,
      data: data,
      queryParameters: queryParameters,
    );
    requests.add(request);
    for (final MapEntry(:key, :value) in answers.entries) {
      if (url.endsWith(key)) {
        return Response<T>(requestOptions: request, data: value as T);
      }
    }
    throw DioException(requestOptions: request);
  }
}

/// Every line under `lib/` that sends a request, as `lib/file.dart:line`.
Set<String> requestCallSites() {
  final call = RegExp(
    r'\b_?dio\s*\.\s*(get|post|put|patch|delete|head|request|download|fetch)'
    r'(?=\s*[<(])',
    caseSensitive: false,
  );
  return {
    for (final file in Directory('lib').listSync(recursive: true))
      if (file is File && file.path.endsWith('.dart'))
        for (final match in call.allMatches(file.readAsStringSync()))
          '${file.path.replaceAll(r'\', '/')}:'
              '${'\n'.allMatches(match.input.substring(0, match.end)).length + 1}',
  };
}

/// The parts of `openapi.yaml` a request can break: path, method, headers,
/// fields, and allowed words. Lengths and formats stay with the server.
class OpenApiContract {
  OpenApiContract.load(String path)
      : _root = loadYaml(File(path).readAsStringSync()) as YamlMap;

  /// Headers the contract describes outside an operation's parameters.
  static const _generalHeaders = {
    Headers.contentTypeHeader,
    'authorization',
    'x-halaqaty-session-id',
  };

  final YamlMap _root;

  YamlMap get _paths => _root['paths'] as YamlMap;

  List<String> problemsOf(
    RequestOptions request, {
    required String token,
    required String session,
  }) {
    final path = request.uri.path.substring(Uri.parse(_baseUrl).path.length);
    final template = _templateOf(path);
    final item = _paths[template] as YamlMap?;
    final operation = item?[request.method.toLowerCase()] as YamlMap?;
    if (operation == null) return ['${request.method} $path: not in contract'];

    final parameters = [
      for (final parameter in [
        ...(item!['parameters'] as YamlList? ?? const []),
        ...(operation['parameters'] as YamlList? ?? const []),
      ])
        _resolve(parameter as YamlMap),
    ];
    return [
      ..._credentialProblems(request, operation, token, session),
      ..._parameterProblems(parameters, 'query', request.queryParameters),
      ..._parameterProblems(parameters, 'header', {
        for (final MapEntry(:key, :value) in request.headers.entries)
          if (!_generalHeaders.contains(key.toLowerCase())) key: value,
      }),
      ..._bodyProblems(request, operation),
    ].map((problem) => '${request.method} $template: $problem').toList();
  }

  /// A literal path wins over one with a placeholder, as on the server.
  String? _templateOf(String path) {
    int placeholders(String template) => '{'.allMatches(template).length;
    final matches = _paths.keys.cast<String>().where((template) {
      final pattern = template.replaceAll(RegExp(r'\{[^}]+\}'), '[^/]+');
      return RegExp('^$pattern\$').hasMatch(path);
    }).toList()
      ..sort((a, b) => placeholders(a).compareTo(placeholders(b)));
    return matches.firstOrNull;
  }

  List<String> _credentialProblems(
    RequestOptions request,
    YamlMap operation,
    String token,
    String session,
  ) {
    final security = (operation['security'] ?? _root['security']) as YamlList;
    final schemes = {
      for (final option in security) ...(option as YamlMap).keys
    };
    return [
      for (final (scheme, header, value) in [
        ('BearerAuth', 'Authorization', 'Bearer $token'),
        ('SessionId', 'X-Halaqaty-Session-ID', session),
      ])
        if (schemes.contains(scheme) && request.headers[header] != value)
          'missing or wrong header $header',
    ];
  }

  List<String> _parameterProblems(
    List<YamlMap> parameters,
    String place,
    Map<String, dynamic> sent,
  ) {
    final declared = {
      for (final parameter in parameters)
        if (parameter['in'] == place) parameter['name'] as String: parameter,
    };
    return [
      for (final name in sent.keys)
        if (!declared.containsKey(name)) 'unknown $place $name',
      for (final MapEntry(key: name, value: parameter) in declared.entries)
        if (sent.containsKey(name))
          ..._valueProblems(
              parameter['schema'] as YamlMap, sent[name], '$place.$name')
        else if (parameter['required'] == true)
          'missing $place $name',
    ];
  }

  List<String> _bodyProblems(RequestOptions request, YamlMap operation) {
    final body = operation['requestBody'] as YamlMap?;
    final data = request.data;
    if (data == null) {
      return [if (body?['required'] == true) 'missing body'];
    }
    if (body == null) return const ['unexpected body'];
    final type = data is FormData ? 'multipart/form-data' : 'application/json';
    final content = (body['content'] as YamlMap)[type] as YamlMap?;
    if (content == null) return ['body is not $type'];
    final schema = content['schema'] as YamlMap;
    if (data is! FormData) return _valueProblems(schema, data, 'body');
    // Every form value is text or a file, so only the names can be compared.
    final names = {
      ...data.fields.map((field) => field.key),
      ...data.files.map((file) => file.key),
    };
    return _fieldProblems(_resolve(schema), names, 'body');
  }

  List<String> _valueProblems(YamlMap node, Object? value, String at) {
    final schema = _resolve(node);
    if (schema['oneOf'] case final YamlList choices) {
      final isAllowed = choices.any(
          (choice) => _valueProblems(choice as YamlMap, value, at).isEmpty);
      return [if (!isAllowed) '$at matches no allowed form'];
    }
    if (value == null) {
      return [if (schema['nullable'] != true) '$at is null'];
    }
    if (schema['allOf'] case final YamlList parts) {
      return [
        for (final part in parts) ..._valueProblems(part as YamlMap, value, at),
      ];
    }
    final isRightType = switch (schema['type']) {
      'object' => value is Map<String, dynamic>,
      'array' => value is List,
      'string' => value is String,
      'integer' => value is int,
      'number' => value is num,
      'boolean' => value is bool,
      final type => throw StateError('Unsupported schema type $type at $at'),
    };
    if (!isRightType) return ['$at is not ${schema['type']}'];
    if (schema['enum'] case final YamlList words when !words.contains(value)) {
      return ['$at does not allow "$value"'];
    }
    return switch (value) {
      Map<String, dynamic>() => [
          ..._fieldProblems(schema, value.keys.toSet(), at),
          for (final MapEntry(:key, value: child) in value.entries)
            if (_propertiesOf(schema)[key] case final YamlMap property)
              ..._valueProblems(property, child, '$at.$key'),
        ],
      List() => [
          for (final item in value)
            ..._valueProblems(schema['items'] as YamlMap, item, '$at[]'),
        ],
      _ => const [],
    };
  }

  List<String> _fieldProblems(YamlMap schema, Set<String> sent, String at) => [
        for (final name in schema['required'] as YamlList? ?? const [])
          if (!sent.contains(name)) 'missing field $at.$name',
        for (final name in sent)
          if (!_propertiesOf(schema).containsKey(name))
            'unknown field $at.$name',
      ];

  static Map<Object?, Object?> _propertiesOf(YamlMap schema) =>
      schema['properties'] as YamlMap? ?? const {};

  YamlMap _resolve(YamlMap node) {
    final reference = node[r'$ref'] as String?;
    if (reference == null) return node;
    Object? target = _root;
    for (final part in reference.substring(2).split('/')) {
      target = (target! as YamlMap)[part];
    }
    return _resolve(target! as YamlMap);
  }
}
