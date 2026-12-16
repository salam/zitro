<?php
// Sets the password of the website's admin page (webpage2/admin.php, user name "admin"). Runs on the web server:
//   ssh -t <server> php .zitro/set_admin_password.php
// Asks for the password without showing it and stores only its hash (ADMIN_PASSWORD_HASH) in secrets.php next to
// the other secrets. ZITRO_SECRETS names another file (tests).
if (PHP_SAPI !== 'cli') {
    exit(1);
}
$file = getenv('ZITRO_SECRETS') ?: getenv('HOME') . '/.zitro/secrets.php';
$terminal = stream_isatty(STDIN);

function ask($question, $terminal) {
    if ($terminal) {
        shell_exec('stty -echo < /dev/tty');  // before the question, so not even a quick paste shows
        echo $question;
    }
    $answer = rtrim((string)fgets(STDIN), "\r\n");
    if ($terminal) {
        shell_exec('stty echo < /dev/tty');
        echo "\n";
    }
    return $answer;
}
function stop($message) {
    fwrite(STDERR, "$message Nothing was changed.\n");
    exit(1);
}

$secrets = is_file($file) ? include $file : [];
if (!is_array($secrets)) {
    stop("$file doesn't return an array.");
}
$password = ask('New admin password (at least 12 characters): ', $terminal);
if (strlen($password) < 12) {
    stop('The password needs at least 12 characters.');
}
if (strlen($password) > 72) {
    stop('The password can have at most 72 characters.');  // bcrypt ignores the rest
}
if ($terminal && ask('Once more: ', $terminal) !== $password) {
    stop('The two passwords differ.');
}

// Written next to the old file and moved over it, so the site never reads half a file
$secrets['ADMIN_PASSWORD_HASH'] = password_hash($password, PASSWORD_BCRYPT);
$new = $file . '.new';
umask(0077);
if (file_put_contents($new, "<?php\nreturn " . var_export($secrets, true) . ";\n") === false || !rename($new, $file)) {
    stop("$file could not be written.");
}
echo "Password set. Log in as \"admin\".\n";
