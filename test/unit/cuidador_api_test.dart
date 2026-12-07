import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lembrebem/backend/cuidador_api.dart';
import 'package:lembrebem/backend/telefone_whatsapp.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const id = '11111111-1111-4111-8111-111111111111';
  const emailAtual = 'cuidador@example.invalid';
  late SupabaseClient client;
  late CuidadorApi api;
  final requests = <http.Request>[];
  var resultado = <Map<String, dynamic>>[];
  var usuario = <String, dynamic>{};
  var falharNaRede = false;
  var falharAuth = false;
  var falharSincronizacao = false;

  http.Response responder(
    http.Request request,
    Object? body, [
    int status = 200,
  ]) {
    return http.Response(
      status == 204 ? '' : jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );
  }

  setUp(() async {
    requests.clear();
    falharNaRede = false;
    falharAuth = false;
    falharSincronizacao = false;
    usuario = {
      'id': id,
      'email': emailAtual,
      'app_metadata': {},
      'user_metadata': {},
      'aud': 'authenticated',
      'created_at': '2026-01-01T00:00:00Z',
    };
    resultado = [
      {
        'id': id,
        'nome': 'Cuidador Teste',
        'email': emailAtual,
        'telefone': '5545999994321',
        'registro_profissional': 'COREN-SP 123456',
      },
    ];
    client = SupabaseClient(
      'https://cuidador.example.invalid',
      'public-test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/auth/v1/user') {
          if (falharAuth) {
            return responder(request, {
              'code': 'validation_failed',
              'msg': 'Alteração recusada',
            }, 400);
          }
          return responder(request, usuario);
        }
        if (falharNaRede) {
          throw http.ClientException('Falha de conexão simulada');
        }
        if (request.method == 'PATCH') {
          if (!request.url.queryParameters.containsKey('select')) {
            if (falharSincronizacao) {
              throw http.ClientException('Falha na sincronização');
            }
            return responder(request, null, 204);
          }
          if (resultado.isEmpty) {
            return responder(request, {
              'code': 'PGRST116',
              'details': 'Results contain 0 rows',
              'message': 'Cannot coerce the result to a single JSON object',
            }, 406);
          }
          return responder(request, resultado.single);
        }
        return responder(request, resultado);
      }),
    );
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': 'token-teste',
        'refresh_token': 'refresh-teste',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': usuario,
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
      email: emailAtual,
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

  test('Telefone inválido bloqueia cadastro e edição antes da rede', () async {
    for (final value in ['', '123', 'telefone']) {
      await expectLater(
        api.registrarCuidador(nome: 'Nome', email: 'a@b.com', telefone: value),
        throwsArgumentError,
      );
      await expectLater(
        api.atualizarPerfil(nome: 'Nome', telefone: value),
        throwsArgumentError,
      );
    }
    expect(requests, isEmpty);
  });

  test('Nome vazio bloqueia a edição antes da rede', () async {
    for (final nome in ['', '   ']) {
      await expectLater(
        api.atualizarPerfil(nome: nome, telefone: '(45) 99999-4321'),
        throwsArgumentError,
      );
    }
    expect(requests, isEmpty);
  });

  test('Edição confirma o usuário e altera apenas o próprio perfil', () async {
    usuario['new_email'] = 'pendente@example.invalid';
    final salvo = await api.atualizarPerfil(
      nome: ' Cuidador Teste ',
      telefone: '+55 (45) 99999-4321',
      registroProfissional: ' COREN-SP 123456 ',
    );
    expect(requests, hasLength(2));
    expect(requests.first.method, 'GET');
    expect(requests.first.url.path, '/auth/v1/user');
    final patch = requests.last;
    expect(patch.method, 'PATCH');
    expect(patch.url.path, '/rest/v1/cuidadores');
    expect(patch.headers['content-profile'], 'app');
    expect(patch.url.queryParameters['id'], 'eq.$id');
    expect(
      patch.url.queryParameters['select'],
      'id,nome,email,telefone,registro_profissional',
    );
    expect(jsonDecode(patch.body), {
      'nome': 'Cuidador Teste',
      'email': emailAtual,
      'telefone': '5545999994321',
      'registro_profissional': 'COREN-SP 123456',
    });
    expect(salvo, {
      ...resultado.single,
      'email_pendente': 'pendente@example.invalid',
    });
  });

  test('Registro profissional opcional pode ser removido', () async {
    for (final registro in [null, '', '   ']) {
      await api.atualizarPerfil(
        nome: 'Cuidador',
        telefone: '45999991234',
        registroProfissional: registro,
      );
      expect(jsonDecode(requests.last.body)['registro_profissional'], isNull);
    }
  });

  test('Edição sem linha retornada não informa sucesso', () async {
    resultado = [];
    await expectLater(
      api.atualizarPerfil(nome: 'Cuidador', telefone: '45999991234'),
      throwsStateError,
    );
  });

  test('Falha ao persistir não retorna um perfil como salvo', () async {
    falharNaRede = true;
    await expectLater(
      api.atualizarPerfil(nome: 'Cuidador', telefone: '45999991234'),
      throwsA(isA<http.ClientException>()),
    );
    expect(requests.first.url.path, '/auth/v1/user');
    expect(requests.last.method, 'PATCH');
  });

  test('DDI internacional não recebe prefixo brasileiro na edição', () async {
    await api.atualizarPerfil(nome: 'Cuidador', telefone: '+1 202-555-0123');
    expect(jsonDecode(requests.last.body)['telefone'], '12025550123');
  });

  test('Alteração de e-mail usa Auth e aguarda confirmação', () async {
    usuario['new_email'] = 'novo@example.invalid';
    final email = await api.solicitarAlteracaoEmail(
      email: '  NOVO@example.invalid  ',
    );
    expect(requests, hasLength(1));
    expect(requests.single.method, 'PUT');
    expect(requests.single.url.path, '/auth/v1/user');
    expect(jsonDecode(requests.single.body), {'email': 'novo@example.invalid'});
    expect(email, {
      'email': emailAtual,
      'email_pendente': 'novo@example.invalid',
    });
  });

  test('Alteração retorna e-mail confirmado imediatamente pelo Auth', () async {
    usuario['email'] = 'novo@example.invalid';
    for (final pendente in [null, '', 'novo@example.invalid']) {
      usuario['new_email'] = pendente;
      final email = await api.solicitarAlteracaoEmail(
        email: 'novo@example.invalid',
      );
      expect(email, {'email': 'novo@example.invalid', 'email_pendente': null});
    }
    expect(requests.every((request) => request.method == 'PUT'), isTrue);
  });

  test('E-mail inválido não faz chamadas de rede', () async {
    for (final email in ['', '   ', 'invalido', 'a@b', 'a b@example.com']) {
      await expectLater(
        api.solicitarAlteracaoEmail(email: email),
        throwsArgumentError,
      );
    }
    expect(requests, isEmpty);
  });

  test('Erro do Auth não altera e-mail na tabela de cuidadores', () async {
    falharAuth = true;
    await expectLater(
      api.solicitarAlteracaoEmail(email: 'novo@example.invalid'),
      throwsA(isA<AuthException>()),
    );
    expect(requests, hasLength(1));
    expect(requests.single.url.path, '/auth/v1/user');
    expect(client.auth.currentUser!.email, emailAtual);
  });

  test('Falha na confirmação da sessão impede salvar o perfil', () async {
    falharAuth = true;
    await expectLater(
      api.atualizarPerfil(nome: 'Cuidador', telefone: '45999991234'),
      throwsA(isA<AuthException>()),
    );
    expect(requests, hasLength(1));
    expect(requests.single.url.path, '/auth/v1/user');
  });

  test('Resposta de outro usuário não permite salvar o perfil', () async {
    usuario['id'] = '22222222-2222-4222-8222-222222222222';
    await expectLater(
      api.atualizarPerfil(nome: 'Cuidador', telefone: '45999991234'),
      throwsStateError,
    );
    expect(requests, hasLength(1));
    expect(requests.single.url.path, '/auth/v1/user');
  });

  test(
    'Leitura preserva e-mail atual enquanto houver confirmação pendente',
    () async {
      usuario['new_email'] = 'pendente@example.invalid';
      final perfil = await api.buscarCuidadorAtual();
      expect(requests.map((request) => request.method), ['GET', 'GET']);
      expect(requests.first.url.path, '/rest/v1/cuidadores');
      expect(requests.first.url.queryParameters['id'], 'eq.$id');
      expect(requests.last.url.path, '/auth/v1/user');
      expect(perfil, {
        ...resultado.single,
        'email_pendente': 'pendente@example.invalid',
      });
    },
  );

  test(
    'Leitura sincroniza somente o e-mail confirmado no próprio perfil',
    () async {
      usuario['email'] = 'confirmado@example.invalid';
      usuario['new_email'] = 'pendente@example.invalid';
      final perfil = await api.buscarCuidadorAtual();
      expect(requests.map((request) => request.method), [
        'GET',
        'GET',
        'PATCH',
      ]);
      final patch = requests.last;
      expect(patch.url.path, '/rest/v1/cuidadores');
      expect(patch.headers['content-profile'], 'app');
      expect(patch.url.queryParameters['id'], 'eq.$id');
      expect(jsonDecode(patch.body), {'email': 'confirmado@example.invalid'});
      expect(perfil!['email'], 'confirmado@example.invalid');
      expect(perfil['email_pendente'], 'pendente@example.invalid');
    },
  );

  test(
    'Perfil legado sincroniza e-mail junto com o telefone obrigatório',
    () async {
      resultado.single['telefone'] = null;
      usuario['email'] = 'confirmado@example.invalid';
      usuario['new_email'] = 'pendente@example.invalid';
      final perfil = await api.buscarCuidadorAtual();
      expect(requests.map((request) => request.method), ['GET', 'GET']);
      expect(perfil!['email'], 'confirmado@example.invalid');
      expect(perfil['telefone'], isNull);
      resultado.single['telefone'] = '5545999994321';
      final salvo = await api.atualizarPerfil(
        nome: 'Cuidador',
        telefone: '(45) 99999-4321',
      );
      expect(requests.map((request) => request.method), [
        'GET',
        'GET',
        'GET',
        'PATCH',
      ]);
      final patch = jsonDecode(requests.last.body) as Map;
      expect(patch['email'], 'confirmado@example.invalid');
      expect(patch['telefone'], '5545999994321');
      expect(salvo['email'], 'confirmado@example.invalid');
      expect(salvo['email_pendente'], 'pendente@example.invalid');
    },
  );

  test('Falha ao consultar Auth mantém o perfil já encontrado', () async {
    falharAuth = true;
    final perfil = await api.buscarCuidadorAtual();
    expect(perfil!['id'], id);
    expect(perfil['nome'], 'Cuidador Teste');
    expect(perfil['email'], emailAtual);
    expect(requests.map((request) => request.method), ['GET', 'GET']);
  });

  test(
    'Falha na sincronização mantém o perfil com e-mail confirmado',
    () async {
      usuario['email'] = 'confirmado@example.invalid';
      usuario['new_email'] = 'pendente@example.invalid';
      falharSincronizacao = true;
      final perfil = await api.buscarCuidadorAtual();
      expect(perfil!['id'], id);
      expect(perfil['email'], 'confirmado@example.invalid');
      expect(perfil['email_pendente'], 'pendente@example.invalid');
      expect(requests.map((request) => request.method), [
        'GET',
        'GET',
        'PATCH',
      ]);
    },
  );

  test('Verificação consulta o estado atual da confirmação no Auth', () async {
    usuario['new_email'] = 'novo@example.invalid';
    expect(await api.verificarAlteracaoEmail(), {
      'email': emailAtual,
      'email_pendente': 'novo@example.invalid',
    });
    usuario['email'] = 'novo@example.invalid';
    usuario['new_email'] = null;
    expect(await api.verificarAlteracaoEmail(), {
      'email': 'novo@example.invalid',
      'email_pendente': null,
    });
    final consultasAuth = requests.where(
      (request) => request.url.path == '/auth/v1/user',
    );
    expect(consultasAuth, hasLength(2));
    expect(consultasAuth.every((request) => request.method == 'GET'), isTrue);
    final sincronizacao = requests.singleWhere(
      (request) => request.method == 'PATCH',
    );
    expect(sincronizacao.url.queryParameters['id'], 'eq.$id');
    expect(jsonDecode(sincronizacao.body), {'email': 'novo@example.invalid'});
  });

  test('Falha do Auth ao verificar confirmação é propagada', () async {
    falharAuth = true;
    await expectLater(
      api.verificarAlteracaoEmail(),
      throwsA(isA<AuthException>()),
    );
    expect(requests.last.url.path, '/auth/v1/user');
    expect(requests.every((request) => request.method == 'GET'), isTrue);
  });
  test('Perfil ausente não consulta nem altera dados de Auth', () async {
    resultado = [];
    expect(await api.buscarCuidadorAtual(), isNull);
    expect(requests, hasLength(1));
    expect(requests.single.url.path, '/rest/v1/cuidadores');
  });
}
