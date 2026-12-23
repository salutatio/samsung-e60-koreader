/* Options E60 : serveur SSH minimal, cle ed25519 seulement (voir default_options.h). */

/* Authentification : cle publique, rien d'autre */
#define DROPBEAR_SVR_PASSWORD_AUTH 0
#define DROPBEAR_SVR_PAM_AUTH 0
#define DROPBEAR_SVR_PUBKEY_AUTH 1
#define MAX_AUTH_TRIES 4
#define AUTH_TIMEOUT 60

/* Ni redirection de ports, ni X11, ni agent, ni sous-systeme sftp */
#define DROPBEAR_X11FWD 0
#define DROPBEAR_SVR_LOCALTCPFWD 0
#define DROPBEAR_SVR_REMOTETCPFWD 0
#define DROPBEAR_SVR_LOCALSTREAMFWD 0
#define DROPBEAR_SVR_REMOTESTREAMFWD 0
#define DROPBEAR_SVR_AGENTFWD 0
#define DROPBEAR_SFTPSERVER 0
#define INETD_MODE 0

/* Cles : ed25519 seulement (hote et utilisateur) */
#define DROPBEAR_ED25519 1
#define DROPBEAR_RSA 0
#define DROPBEAR_DSS 0
#define DROPBEAR_ECDSA 0
#define DROPBEAR_SK_KEYS 0

/* Echange de cles : hybrides post-quantiques + x25519 */
#define DROPBEAR_MLKEM768 1
#define DROPBEAR_SNTRUP761 1
#define DROPBEAR_CURVE25519 1
#define DROPBEAR_ECDH 0
#define DROPBEAR_DH_GROUP14_SHA1 0
#define DROPBEAR_DH_GROUP14_SHA256 0
#define DROPBEAR_DH_GROUP16 0
#define DROPBEAR_DH_GROUP1 0

/* Chiffrement : chacha20-poly1305, aes-ctr + hmac-sha2-256 */
#define DROPBEAR_CHACHA20POLY1305 1
#define DROPBEAR_AES128 1
#define DROPBEAR_AES256 1
#define DROPBEAR_3DES 0
#define DROPBEAR_ENABLE_CTR_MODE 1
#define DROPBEAR_ENABLE_CBC_MODE 0
#define DROPBEAR_ENABLE_GCM_MODE 0
#define DROPBEAR_SHA1_HMAC 0
#define DROPBEAR_SHA2_256_HMAC 1

#define DROPBEAR_SMALL_CODE 0
#define DO_MOTD 0
#define DROPBEAR_DELAY_HOSTKEY 0
#define DROPBEAR_PIDFILE "/tmp/e60_ssh/dropbear.pid"

/* scp (cote serveur) est un lien dans /tmp/e60_ssh/bin */
#define DEFAULT_ROOT_PATH "/sbin:/usr/sbin:/bin:/usr/bin:/usr/local/bin:/tmp/e60_ssh/bin"
#define DEFAULT_PATH DEFAULT_ROOT_PATH
