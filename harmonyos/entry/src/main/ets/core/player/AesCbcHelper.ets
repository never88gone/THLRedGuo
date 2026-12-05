import cryptoFramework from '@ohos.security.cryptoFramework';

export async function decryptAes128Cbc(
  cipherBytes: Uint8Array,
  keyBytes: Uint8Array,
  ivBytes: Uint8Array
): Promise<Uint8Array> {
  if (cipherBytes.length === 0) {
    return cipherBytes;
  }
  if (keyBytes.length !== 16 || ivBytes.length !== 16) {
    throw new Error('AES-128-CBC 密钥或 IV 长度必须为 16 字节');
  }
  const symKeyGenerator = cryptoFramework.createSymKeyGenerator('AES128');
  const keyBlob: cryptoFramework.DataBlob = { data: keyBytes };
  const symKey = await symKeyGenerator.convertKey(keyBlob);
  const ivParams: cryptoFramework.IvParamsSpec = {
    algName: 'IvParamsSpec',
    iv: { data: ivBytes }
  };
  const cipher = cryptoFramework.createCipher('AES128|CBC|PKCS7');
  await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, ivParams);
  const inputBlob: cryptoFramework.DataBlob = { data: cipherBytes };
  const plainBlob = await cipher.doFinal(inputBlob);
  return plainBlob.data;
}
