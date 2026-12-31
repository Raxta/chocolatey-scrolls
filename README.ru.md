# Scrolls для Chocolatey

[English](README.md) · [Описание пакета](scrolls.nuspec) · [Проверка](VERIFICATION.txt)

Пакет устанавливает исходный исполняемый файл для Windows x64 из выпуска [Scrolls v0.1.2](https://github.com/Raxta/scrolls/releases/tag/v0.1.2). Scrolls поддерживает Chocolatey напрямую. В этой версии исправлен сбой при запуске, когда размер стартового сообщения равен 512 байтам. Отдельной программы запуска из v0.1.0 в пакете нет.

Chocolatey создаёт стандартную команду-посредник (shim) в `$env:ChocolateyInstall\bin\scrolls.exe`. Она вызывает единственный исполняемый файл приложения `lib\scrolls\tools\scrolls.exe`. Файл `scrolls.package` рядом с ним включает режим Chocolatey. Сохраните этот файл на месте.

## Сборка локального пакета

Понадобятся Git, PowerShell, Go 1.27 или новее, GitHub CLI с доступом к открытым аттестациям и Chocolatey CLI. Go нужен для запуска проверки выпуска. Пакет использует уже собранный исполняемый файл из выпуска.

Начните в папке с `scrolls.nuspec`. Прочитайте сценарии и [независимо сверьте открытый ключ](https://github.com/Raxta/scrolls/blob/v0.1.2/docs/release.ru.md). Сохраните копию исходников приложения без изменений. При любой ошибке остановитесь.

```powershell
$ErrorActionPreference = 'Stop'
$work = (New-Item -ItemType Directory -Path (Join-Path $PWD "bin\build-$([guid]::NewGuid())")).FullName
$checkout = Join-Path $work 'scrolls'
$release = Join-Path $work 'release'
$out = Join-Path $work 'package'
git -c core.autocrlf=false clone --depth 1 --branch v0.1.2 https://github.com/Raxta/scrolls.git $checkout
if ($LASTEXITCODE -ne 0) { throw 'Clone failed' }
gh release download v0.1.2 --repo Raxta/scrolls --dir $release -p scrolls-v0.1.2-windows-amd64.zip -p manifest.json -p manifest.json.sig -p SHA256SUMS
if ($LASTEXITCODE -ne 0) { throw 'Download failed' }
& .\build.ps1 -Checkout $checkout -ReleaseDir $release -OutputDir $out
$feed = (New-Item -Type Directory -Path "$out\feed").FullName
Push-Location "$out\stage"
try { choco pack scrolls.nuspec --output-directory $feed } finally { Pop-Location }
if ($LASTEXITCODE -ne 0) { throw 'Packaging failed' }
Get-FileHash "$feed\scrolls.0.1.2.nupkg" -Algorithm SHA256 | Format-List
```

Сценарий сверяет аттестации GitHub с процессом сборки, коммитом и тегом. Затем проверяет подпись ML-DSA-65 владельца на манифесте, контрольные суммы и содержимое ZIP. Подписанный манифест охватывает ZIP выпуска. Проверьте пакет и сценарии отдельно. В пакет входят лицензия MIT и сведения о сторонних компонентах.

## Проверка и установка

Используйте отдельную тестовую Windows x64 с собственной установкой Chocolatey. Оставьте защиту ОС включённой. Убедитесь, что нет другой команды или пакета `scrolls`. Сценарий проверяет копию подготовленных файлов во временном профиле. Он проверяет отказ при подмене файлов, прерывании распаковки, занятом порте и блокировке файлов, а также команды управления пакетом, повторный запуск и остановку. Последней строкой должно быть `PASS`.

```powershell
& .\test.ps1 -Stage "$out\stage" -WorkDir "$out\check"
```

Изучите nupkg и выполните проверку по [VERIFICATION.txt](VERIFICATION.txt). Укажите в `$feed` абсолютный путь к локальной папке проверенных пакетов.

```powershell
choco install scrolls --version=0.1.2 --source="$feed"
if ($LASTEXITCODE -ne 0) { throw 'Install failed' }
```

Установщик проверяет ZIP перед распаковкой и исполняемый файл перед его размещением. Он не создаёт профиль и не запускает сервер. Откройте обычный терминал. До запуска Scrolls убедитесь, что команда ведёт к shim Chocolatey, а версия равна v0.1.2 и соответствует коммиту [d4aa474](https://github.com/Raxta/scrolls/commit/d4aa474386369b092efeadd4990477bf0b562dff).

```powershell
Get-Command scrolls
scrolls --version
scrolls start
scrolls status
```

При первом запуске введите в скрытых запросах два разных случайных токена. Они сохраняются в закрытом профиле в открытом виде. Используйте только локальный адрес. Любой клиент с доступом к порту HTTP может читать данные. При необходимости задайте другой порт через `scrolls start --listen 127.0.0.1:18081`. Используйте адрес из вывода `status` и продолжайте с шага 2 [инструкции первого запуска](https://github.com/Raxta/scrolls/blob/v0.1.2/docs/first-run.ru.md).

## Обновление или удаление

Каждый пользователь должен выполнить `scrolls stop` и проверить остановку через `scrolls status` (код 3). Сохраните все профили `%LOCALAPPDATA%\Scrolls-Chocolatey` со скрытыми файлами в защищённое место. Проверьте каждую копию. У ZIP отдельный профиль в `%LOCALAPPDATA%\Scrolls`. Не используйте один каталог данных для двух серверов.

Если в локальной сборке 0.1.1 после `scrolls stop` команда `scrolls status` выводит `State: failed or unknown`, убедитесь, что сервер завершился и в журнале этой попытки есть `managed startup was not acknowledged`. Только тогда один раз повторите запуск на локальном адресе с другим числом цифр в номере порта. Например, если использовался порт 8080, выполните `scrolls start --listen 127.0.0.1:0`. Остановите сервер командой `scrolls stop` и проверьте, что `scrolls status` выводит `State: stopped`. Если причина неясна или сбой повторился, остановитесь и сохраните профиль.

Для обновления с 0.1.0 или локальной сборки 0.1.1 выполните следующую команду с проверенной локальной папкой пакетов.

```powershell
choco upgrade scrolls --version=0.1.2 --source="$feed"
if ($LASTEXITCODE -ne 0) { throw 'Upgrade failed' }
```

Проверьте версию и снова запустите Scrolls в обычном терминале. Программа откроет прежний профиль Chocolatey. Для удаления остановите сервер, сохраните и проверьте копию, затем выполните `choco uninstall scrolls`. После переустановки программа снова откроет сохранённый профиль. Управляйте пакетом через Chocolatey. При вызове `install`, `update`, `rollback` и `uninstall` Scrolls подскажет команды Chocolatey.

## Восстановление после прерывания

При несовпадении контрольной суммы остановитесь и получите проверенный пакет. Если файлы заняты, остановите все экземпляры перед повтором. После прерывания сохраните профили и журналы. Проверьте `choco list --exact scrolls`, shim, установленную программу и файл маркера. Не запускайте неполную установку и не переименовывайте временные файлы.

Chocolatey может удалить прежний пакет до размещения нового исполняемого файла. Запись в списке пакетов ещё не гарантирует успешной установки. Если после обычной установки файлов по-прежнему не хватает, повторно проверьте локальный пакет и убедитесь, что все пользователи остановили Scrolls. Используйте `--force` только для такого восстановления.

```powershell
choco install scrolls --force --version=0.1.2 --source="$feed"
if ($LASTEXITCODE -ne 0) { throw 'Repair failed' }
Get-Command scrolls
scrolls --version
```

Для проверки скопируйте весь каталог `data` из резервной копии в отдельную закрытую рабочую папку. Оставьте резервную копию и исходный каталог без изменений. Замена исходного каталога изменит его идентификатор и помешает запуску. Используйте версию Scrolls, которая записала данные. Проверьте рабочую копию через `scrolls validate --data-dir $copy`. После успешной проверки запустите `scrolls serve --data-dir $copy --listen 127.0.0.1:18080` с разными временными токенами в переменных среды `SCROLLS_HARNESS_TOKEN` и `SCROLLS_AGENT_TOKEN`. Сервер может изменять рабочую копию. Для остановки нажмите Ctrl+C.
