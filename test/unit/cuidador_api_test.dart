import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lembrebem/backend/cuidador_api.dart';
import 'package:lembrebem/backend/telefone_whatsapp.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const id = '11111111-1111-4111-8111-111111111111';
  late SupabaseClient client;
  late CuidadorApi api;
  final requests = <http.Request>[];
  var resultado = <Map<String, String>>[];

  setUp(() async {
    requests.clear();
    resultado = [
      {'id': id},
    ];
    client = SupabaseClient(
      'https://cuidador.example.invalid',
      'public-test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.method == 'PATCH' && resultado.isEmpty) {
          return http.Response(
            jsonEncode({
              'code': 'PGRST116',
              'details': 'Results contain 0 rows',
              'message': 'Cannot coerce the result to a single JSON object',
            }),
            406,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response(
          jsonEncode(request.method == 'PATCH' ? resultado.single : resultado),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': 'token-teste',
        'refresh_token': 'refresh-teste',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': {
          'id': id,
          'app_metadata': {},
          'user_metadata': {},
          'aud': 'authenticated',
          'created_at': '2026-01-01T00:00:00Z',
        },
      }),
    );
    api = CuidadorApi(client: client);
  });

  tearDown(() => client.dispose());

  test('Normaliza DDD e DDI sem cortar número colado', () {
    expect(normalizarTelefoneWhatsApp('(45) 99999-1234'), '5545999991234');
    expect(normalizarTelefoneWhatsApp('45 3333-1234'), '554533331234');
    expect(normalizarTelefoneWhatsApp('+55 (45) 99999-1234'), '5545999991234');
    expect(normalizarTelefoneWhatsApp('5545999991234'), '5545999991234');
    expect(normalizarTelefoneWhatsApp('+1 202-555-0123'), '12025550123');
    for (final value in [
      '',
      '123',
      '99999-1234',
      'abc45999991234',
      '00 12345678901',
      '45+999991234',
    ]) {
      expect(normalizarTelefoneWhatsApp(value), isNull, reason: value);
    }
  });

  test('Cadastro envia telefone normalizado no perfil autenticado', () async {
    await api.registrarCuidador(
      nome: 'Cuidador',
      email: 'cuidador@example.invalid',
      telefone: '(45) 99999-1234',
    );
    expect(requests, hasLength(1));
    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/rest/v1/cuidadores');
    expect(requests.single.headers['content-profile'], 'app');
    final body = jsonDecode(requests.single.body) as Map;
    expect(body['id'], id);
    expect(body['telefone'], '5545999991234');
    expect(body.keys, isNot(contains('ativo')));
  });

  test('Vazio e inválido bloqueiam cadastro e edição antes da rede', () async {
    for (final value in ['', '123', 'telefone']) {
      await expectLater(
        api.registrarCuidador(nome: 'Nome', email: 'a@b.com', telefone: value),
        throwsArgumentError,
      );
      await expectLater(
        api.atualizarTelefone(telefone: value),
        throwsArgumentError,
      );
    }
    expect(requests, isEmpty);
  });

  test('Edição altera somente telefone do próprio cuidador', () async {
    await api.atualizarTelefone(telefone: '+55 (45) 99999-4321');
    expect(requests, hasLength(1));
    expect(requests.single.method, 'PATCH');
    expect(requests.single.url.queryParameters['id'], 'eq.$id');
    expect(requests.single.url.queryParameters['select'], 'id');
    expect(jsonDecode(requests.single.body), {'telefone': '5545999994321'});
  });

  test('Edição sem linha retornada não informa sucesso', () async {
    resultado = [];
    await expectLater(
      api.atualizarTelefone(telefone: '45999991234'),
      throwsStateError,
    );
  });

  test('DDD internacional não recebe prefixo brasileiro na edição', () async {
    await api.atualizarTelefone(telefone: '+1 202-555-0123');
    expect(jsonDecode(requests.single.body), {'telefone': '12025550123'});
  });
}
