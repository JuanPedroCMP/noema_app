<div align="center">
  <img src="assets/brand/noema_app_icon.svg" width="96" alt="Logo do Noema">
  <h1>Noema</h1>
  <p><strong>Um ambiente de aprendizagem para conectar ideias, praticar e revisar conhecimento.</strong></p>
  <p>
    <a href="https://github.com/JuanPedroCMP/noema_app/releases/latest"><strong>Baixar a versão mais recente</strong></a>
    ·
    <a href="user_manual.markdown">Manual do usuário</a>
    ·
    <a href="https://github.com/JuanPedroCMP/noema_app">Código-fonte</a>
  </p>
</div>

## Sobre o projeto

O Noema é um aplicativo multiplataforma de apoio ao estudo. Seu propósito é
reunir, em um só fluxo, a organização de conhecimento, a produção de anotações,
a prática de exercícios e a revisão espaçada. Em vez de tratar cada recurso
como uma ferramenta isolada, o aplicativo relaciona notas, conceitos,
exercícios e flashcards a uma estrutura visual de conhecimento.

O projeto explora como recursos de aprendizagem ativa e ferramentas de
inteligência artificial podem apoiar a criação e a revisão de materiais de
estudo. A IA auxilia tarefas selecionadas; o usuário mantém o controle sobre o
conteúdo e as alterações propostas.

## Downloads

Os pacotes abaixo apontam para os artefatos da versão mais recente. Consulte a
[página de releases](https://github.com/JuanPedroCMP/noema_app/releases/latest)
para notas de versão, todos os arquivos disponíveis e eventuais atualizações.

| Plataforma | Download | Instalação |
| --- | --- | --- |
| Windows | [Noema para Windows (.zip)](https://github.com/JuanPedroCMP/noema_app/releases/latest/download/noema-windows.zip) | Extraia o ZIP e execute `noema.exe`. |
| Linux — recomendado | [Noema para Linux (.AppImage)](https://github.com/JuanPedroCMP/noema_app/releases/latest/download/noema-linux.AppImage) | Execute `chmod +x noema-linux.AppImage` e depois `./noema-linux.AppImage`. |
| Linux — Debian/Ubuntu | [Pacote .deb](https://github.com/JuanPedroCMP/noema_app/releases/latest/download/noema-linux.deb) | Instale pelo gerenciador de pacotes da distribuição. |
| Linux — Fedora/openSUSE | [Pacote .rpm](https://github.com/JuanPedroCMP/noema_app/releases/latest/download/noema-linux.rpm) | Instale pelo gerenciador de pacotes da distribuição. |
| Linux — Arch | [Pacote .pkg.tar.zst](https://github.com/JuanPedroCMP/noema_app/releases/latest/download/noema-linux.pkg.tar.zst) | Instale com o gerenciador de pacotes da distribuição. |
| Android | [Noema para Android (.apk)](https://github.com/JuanPedroCMP/noema_app/releases/latest/download/noema-android.apk) | Instale o APK; o Android pode solicitar autorização para instalar apps baixados. |
| Android — distribuição | [Android App Bundle (.aab)](https://github.com/JuanPedroCMP/noema_app/releases/latest/download/noema-android.aab) | Formato destinado à publicação e distribuição pela Google Play; não é instalado diretamente como um APK. |
| macOS | [Noema para macOS (.zip)](https://github.com/JuanPedroCMP/noema_app/releases/latest/download/noema-macos.zip) | Extraia o ZIP e abra o aplicativo. A integração OAuth do Google Drive não está configurada para macOS. |

O release também disponibiliza o [arquivo de checksums
SHA-256](https://github.com/JuanPedroCMP/noema_app/releases/latest/download/SHA256SUMS.txt)
para verificar os downloads.

## Funcionalidades

- **Grafos de conhecimento:** crie e conecte conceitos, organize visualmente
  assuntos e use assistência de IA em fluxos de criação e edição.
- **Notas:** escreva em um editor rico, relacione anotações a conceitos,
  acompanhe versões e importe ou exporte conteúdo.
- **Exercícios:** pratique com questões dissertativas, no estilo Feynman ou de
  múltipla escolha, associadas aos tópicos estudados.
- **Flashcards e revisão:** transforme conteúdo em cartões e organize revisões
  com repetição espaçada.
- **Sessões de estudo:** reúna questões em sessões e acompanhe o progresso.
- **Assistente e busca:** encontre conteúdo e use ferramentas de IA para apoiar
  tarefas de estudo, geração e revisão.
- **Fila de tarefas:** acompanhe trabalhos de IA persistidos localmente e
  executados em segundo plano quando a plataforma permitir.
- **Backup:** exporte ou importe backups e conecte uma conta Google Drive para
  sincronizar snapshots.
- **Personalização:** configure aparência, tipografia, preferências e idioma.

Para instruções de uso tela a tela, consulte o
[manual do usuário](user_manual.markdown).

## Arquitetura em resumo

O aplicativo é um cliente Flutter organizado por funcionalidades. A interface
apresenta os fluxos de estudo; providers coordenam estado e dependências; cada
funcionalidade reúne suas páginas, serviços e acesso a dados.

```mermaid
flowchart LR
    UI[Interface Flutter] --> NAV[GoRouter]
    UI --> STATE[Riverpod]
    NAV --> FEATURES[Módulos por funcionalidade]
    STATE --> FEATURES
    FEATURES --> SERVICES[Serviços e DAOs]
    SERVICES --> DB[(SQLite local<br/>Drift)]
    SERVICES --> API[Cliente OpenAPI + Dio]
    API --> BACKEND[API do Noema]
    SERVICES -. autorização e transferência direta .-> DRIVE[Google Drive]
```

- **Interface e navegação:** Flutter e Material 3, com rotas definidas no
  `go_router`.
- **Estado e ciclo de vida:** Riverpod coordena providers, autenticação,
  preferências e serviços.
- **Persistência local:** Drift mapeia o banco SQLite; DAOs concentram as
  consultas e gravações. O banco fica no diretório de suporte do aplicativo,
  fora do diretório do projeto.
- **Integração com o servidor:** o cliente Dart gerado a partir de OpenAPI,
  transportado por Dio, comunica-se com a API do Noema para autenticação,
  recursos remotos e operações de IA.
- **Google Drive:** os bytes dos snapshots são transferidos entre o cliente e
  o Drive. A API do Noema verifica a vinculação da conta e mantém metadados de
  backup; ela não recebe o conteúdo dos snapshots. O fluxo é descrito em
  [Google Drive OAuth](docs/google-drive-oauth-setup.md).
- **Tarefas em segundo plano:** há uma fila persistente de tarefas. A execução
  depende dos recursos e das políticas de cada sistema operacional; no Linux,
  o agendador baseado em `systemd` é experimental.

Os dados de estudo são mantidos localmente pelo aplicativo. Recursos que
dependem do servidor, como autenticação, IA e integrações, precisam de conexão
com a internet. O backup no Google Drive é uma integração opcional, não uma
substituição do banco local.

## Tecnologias

- Flutter e Dart
- Riverpod e GoRouter
- Drift e SQLite
- Dio e cliente OpenAPI gerado
- Google Sign-In / OAuth com PKCE para os fluxos documentados
- FSRS para repetição espaçada
- Flutter Quill para edição de texto rico

## Executar em desenvolvimento

### Requisitos

- Flutter SDK com uma versão do Dart compatível com a restrição do
  [`pubspec.yaml`](pubspec.yaml).
- Para compilar no Linux: ferramentas de build CMake/Ninja, Clang e bibliotecas
  GTK 3 de desenvolvimento.
- Para compilar no Windows: Visual Studio ou Build Tools com a carga de
  trabalho **Desktop development with C++**.
- Para Android: Android Studio, Android SDK e um dispositivo ou emulador.

### Baixar o código e instalar dependências

```bash
git clone https://github.com/JuanPedroCMP/noema_app.git
cd noema_app
flutter pub get
```

### Configurar Google Drive

Essa etapa é necessária para desenvolver ou testar a integração com Google
Drive. As configurações locais são ignoradas pelo Git.

Para Linux e Windows:

```bash
cp config/google_oauth_desktop.example.json config/google_oauth_desktop.json
```

Preencha o ID do cliente OAuth para desktop e o segredo do cliente público,
conforme o [guia de configuração OAuth](docs/google-drive-oauth-setup.md).
Esse segredo pertence ao fluxo OAuth de aplicativo instalado e é incorporado
ao cliente; não o reutilize como segredo de servidor.

Para Android:

```bash
cp config/google_oauth_android.example.json config/google_oauth_android.json
```

Preencha `GOOGLE_OAUTH_SERVER_CLIENT_ID` com o ID do cliente Web indicado no
guia OAuth. O identificador do cliente Android é associado ao pacote e à
assinatura do aplicativo.

### Executar

```bash
# Linux
flutter run -d linux --dart-define-from-file=config/google_oauth_desktop.json

# Windows
flutter run -d windows --dart-define-from-file=config/google_oauth_desktop.json

# Android: substitua <dispositivo> por um dispositivo/emulador listado
# por `flutter devices`.
flutter run -d <dispositivo> --dart-define-from-file=config/google_oauth_android.json
```

O aplicativo usa a API configurada no cliente em
[`lib/core/network/api_client.dart`](lib/core/network/api_client.dart). Para
executar a aplicação integrada, essa API deve estar acessível.

## Build e testes

Builds release para as plataformas de distribuição são produzidos pelo
[workflow de CI](.github/workflows/build.yml) e publicados na
[página de releases](https://github.com/JuanPedroCMP/noema_app/releases).
Para compilar localmente:

```bash
flutter build linux --release --dart-define-from-file=config/google_oauth_desktop.json
flutter build windows --release --dart-define-from-file=config/google_oauth_desktop.json
flutter build apk --release --dart-define-from-file=config/google_oauth_android.json
```

Para executar as verificações locais:

```bash
flutter analyze
flutter test
```

## Organização do repositório

```text
lib/
  core/       infraestrutura compartilhada, banco, tema, rede e navegação
  feature/    módulos de autenticação, notas, grafos, exercícios e estudo
  shared/     componentes e serviços reutilizados
  l10n/       arquivos de localização
openapi/      cliente Dart gerado a partir do contrato OpenAPI
docs/         guias técnicos e de configuração
test/         testes automatizados
```

## Documentação

- [Manual do usuário](user_manual.markdown)
- [Configuração do Google Drive OAuth](docs/google-drive-oauth-setup.md)
- [Contrato e cliente OpenAPI](openapi/README.md)
- [Releases e downloads](https://github.com/JuanPedroCMP/noema_app/releases/latest)
