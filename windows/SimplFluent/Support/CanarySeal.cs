using System.Buffers.Binary;
using System.IO;
using System.IO.Compression;
using System.Security.Cryptography;

namespace Simpl.Support;

/// <summary>
/// (0.3.125) A canary tester's recording sealed on this PC for the owner alone (simplcourses.com/canary/admin opens it
/// with site/public/canary/admin/seal.js; scripts/dev/canary-test.mjs checks the two agree). Each item gets a one-time
/// ECDH P-256 key of its own; the secret it shares with the owner's public key, through HKDF-SHA-256 (a random salt,
/// "simpl-canary-v1"), is an AES-256-GCM key, the item's id its additional data. The site keeps only what comes out:
/// 1 · the one-time public key (65 bytes) · the salt (16) · the nonce (12) · the ciphertext and its tag (16).
/// </summary>
public static class CanarySeal
{
    private static readonly byte[] Info = "simpl-canary-v1"u8.ToArray();
    public const int Overhead = 1 + 65 + 16 + 12 + 16;

    /// <summary>An item sealed for the owner's public key (65 bytes, uncompressed).</summary>
    public static byte[] Seal(byte[] owner, byte[] id, ReadOnlySpan<byte> plain)
    {
        if (owner.Length != 65 || owner[0] != 4) throw new ArgumentException("not a P-256 public key", nameof(owner));
        if (id.Length != 16) throw new ArgumentException("an item's id is 16 bytes", nameof(id));
        using var peer = ECDiffieHellman.Create(new ECParameters
        {
            Curve = ECCurve.NamedCurves.nistP256,
            Q = new ECPoint { X = owner[1..33], Y = owner[33..65] },
        });
        using var mine = ECDiffieHellman.Create(ECCurve.NamedCurves.nistP256);
        var secret = mine.DeriveRawSecretAgreement(peer.PublicKey);
        var salt = RandomNumberGenerator.GetBytes(16);
        var nonce = RandomNumberGenerator.GetBytes(12);
        var key = HKDF.DeriveKey(HashAlgorithmName.SHA256, secret, 32, salt, Info);
        CryptographicOperations.ZeroMemory(secret);
        var q = mine.ExportParameters(false).Q;
        var sealedItem = new byte[Overhead + plain.Length];
        sealedItem[0] = 1;
        sealedItem[1] = 4;
        q.X!.CopyTo(sealedItem, 2);
        q.Y!.CopyTo(sealedItem, 34);
        salt.CopyTo(sealedItem, 66);
        nonce.CopyTo(sealedItem, 82);
        using (var gcm = new AesGcm(key, 16))
            gcm.Encrypt(nonce, plain, sealedItem.AsSpan(94, plain.Length), sealedItem.AsSpan(94 + plain.Length, 16), id);
        CryptographicOperations.ZeroMemory(key);
        return sealedItem;
    }

    /// <summary>The owner's key's fingerprint, as the admin center shows it: the first 16 bytes of its SHA-256, in hex.</summary>
    public static string Fingerprint(byte[] owner) => Convert.ToHexString(SHA256.HashData(owner).AsSpan(0, 16)).ToLowerInvariant();

    public static byte[] Gzip(byte[] plain)
    {
        using var ms = new MemoryStream();
        using (var gz = new GZipStream(ms, CompressionLevel.Optimal, leaveOpen: true)) gz.Write(plain);
        return ms.ToArray();
    }

    /// <summary>One item as the site keeps it: what (1 what happened, 2 a picture), its id, when, and its sealed bytes.</summary>
    public sealed record Item(byte Kind, byte[] Id, long At, byte[] Data);

    /// <summary>Items packed to be sent ("SCB1", then kind · id · when · length · bytes for each, big-endian; site/src/canary.js).</summary>
    public static byte[] Pack(IReadOnlyCollection<Item> items)
    {
        var size = 4 + items.Sum(i => 29 + i.Data.Length);
        var b = new byte[size];
        BinaryPrimitives.WriteUInt32BigEndian(b, 0x53434231);
        var o = 4;
        foreach (var it in items)
        {
            b[o] = it.Kind;
            it.Id.CopyTo(b, o + 1);
            BinaryPrimitives.WriteUInt64BigEndian(b.AsSpan(o + 17), (ulong)Math.Max(0, it.At));
            BinaryPrimitives.WriteUInt32BigEndian(b.AsSpan(o + 25), (uint)it.Data.Length);
            it.Data.CopyTo(b, o + 29);
            o += 29 + it.Data.Length;
        }
        return b;
    }
}
