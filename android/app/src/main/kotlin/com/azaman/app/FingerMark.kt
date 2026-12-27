package com.azaman.app

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey

// A key the system destroys when a finger or a face is added to the phone. It
// encrypts nothing: whether it still stands says whether the fingers are the
// ones the account's owner vouched for. See lib/services/finger_owner.dart.
object FingerMark {
    private const val STORE = "AndroidKeyStore"
    private const val WAY = "AES/CBC/PKCS7Padding"

    /** Fails on a phone without a finger or face that is strong enough. */
    fun make(name: String): String {
        val key = KeyGenParameterSpec.Builder(name, KeyProperties.PURPOSE_ENCRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_CBC)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_PKCS7)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
            .build()
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE).apply { init(key) }.generateKey()
        check(holds(name)) { "The key does not stand." }
        return name
    }

    fun holds(name: String): Boolean = cipher(name) != null

    /**
     * Yes only when the finger or face also turned the key. A weak face, which a
     * phone may know besides, cannot, and adding one does not destroy the key.
     */
    fun ask(activity: FragmentActivity, name: String, reason: String, result: MethodChannel.Result) {
        val cipher = cipher(name) ?: return result.success(false)
        val answers = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(shown: BiometricPrompt.AuthenticationResult) {
                val turned = try {
                    shown.cryptoObject?.cipher?.doFinal(ByteArray(1)) != null
                } catch (_: Exception) {
                    false
                }
                result.success(turned)
            }

            override fun onAuthenticationError(code: Int, words: CharSequence) = when (code) {
                BiometricPrompt.ERROR_USER_CANCELED,
                BiometricPrompt.ERROR_NEGATIVE_BUTTON,
                BiometricPrompt.ERROR_CANCELED,
                BiometricPrompt.ERROR_TIMEOUT -> result.success(false)
                BiometricPrompt.ERROR_LOCKOUT,
                BiometricPrompt.ERROR_LOCKOUT_PERMANENT -> result.error("LockedOut", null, null)
                BiometricPrompt.ERROR_NO_BIOMETRICS -> result.error("NotEnrolled", null, null)
                else -> result.error("finger_mark", "$code", null)
            }
        }
        BiometricPrompt(activity, ContextCompat.getMainExecutor(activity), answers).authenticate(
            BiometricPrompt.PromptInfo.Builder()
                .setTitle(reason)
                .setNegativeButtonText("Use PIN")
                .setAllowedAuthenticators(BIOMETRIC_STRONG)
                .setConfirmationRequired(false)
                .build(),
            BiometricPrompt.CryptoObject(cipher),
        )
    }

    /** Null when there is no key, or the system destroyed it. */
    private fun cipher(name: String): Cipher? {
        val key = store().getKey(name, null) as? SecretKey ?: return null
        return try {
            Cipher.getInstance(WAY).apply { init(Cipher.ENCRYPT_MODE, key) }
        } catch (_: KeyPermanentlyInvalidatedException) {
            null
        }
    }

    fun forget(name: String) = store().deleteEntry(name)

    private fun store() = KeyStore.getInstance(STORE).apply { load(null) }
}
