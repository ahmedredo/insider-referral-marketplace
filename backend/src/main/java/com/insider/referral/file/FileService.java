package com.insider.referral.file;

import java.io.IOException;
import java.io.InputStream;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Set;
import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile;

import com.insider.referral.common.ApiException;
import com.insider.referral.request.ReferralRequestRepository;
import com.insider.referral.security.AuthPrincipal;
import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;

@Service
public class FileService {
    private static final Set<String> IMAGE_OR_PDF = Set.of("application/pdf", "image/png", "image/jpeg", "image/webp");
    private static final Duration URL_TTL = Duration.ofMinutes(5);

    private final FileRepository files;
    private final StorageService storage;
    private final SettingsService settings;
    private final ReferralRequestRepository requests;
    private final Clock clock;

    public FileService(FileRepository files, StorageService storage, SettingsService settings,
                       ReferralRequestRepository requests, Clock clock) {
        this.files = files;
        this.storage = storage;
        this.settings = settings;
        this.requests = requests;
        this.clock = clock;
    }

    public record DownloadUrl(String url, Instant expiresAt) {}

    @Transactional
    public StoredFile upload(Long ownerId, StoredFile.Purpose purpose, MultipartFile file) {
        if (file == null || file.isEmpty()) throw ApiException.badRequest("FILE_REQUIRED", "File is required");
        String mime = sniffMime(file);
        long max;
        switch (purpose) {
            case PHOTO -> {
                if (!mime.startsWith("image/")) throw ApiException.badRequest("PHOTO_MUST_BE_IMAGE", "Photo must be an image");
                max = settings.getLong(SettingKey.PROOF_MAX_BYTES);
            }
            default -> {
                if (!IMAGE_OR_PDF.contains(mime)) throw ApiException.badRequest("UNSUPPORTED_FILE", "Only images or PDF");
                max = settings.getLong(SettingKey.PROOF_MAX_BYTES);
            }
        }
        if (file.getSize() > max) throw ApiException.badRequest("FILE_TOO_LARGE", "File exceeds " + max + " bytes");

        String key = purpose.name().toLowerCase() + "/" + ownerId + "/" + UUID.randomUUID();
        try (InputStream in = file.getInputStream()) {
            storage.put(key, in, file.getSize(), mime);
        } catch (IOException e) {
            throw new IllegalStateException("Upload failed", e);
        }
        StoredFile f = new StoredFile();
        f.setOwnerId(ownerId);
        f.setStorageKey(key);
        f.setPurpose(purpose);
        f.setOriginalName(file.getOriginalFilename());
        f.setMime(mime);
        f.setSize(file.getSize());
        f.setCreatedAt(Instant.now(clock));
        return files.save(f);
    }

    public StoredFile requireOwnedAny(Long fileId, Long ownerId) {
        StoredFile f = files.findById(fileId).orElseThrow(() -> ApiException.notFound("File"));
        if (!f.getOwnerId().equals(ownerId)) throw ApiException.forbidden("File does not belong to you");
        return f;
    }

    public StoredFile requireOwned(Long fileId, Long ownerId, StoredFile.Purpose purpose) {
        StoredFile f = files.findById(fileId).orElseThrow(() -> ApiException.notFound("File"));
        if (!f.getOwnerId().equals(ownerId) || f.getPurpose() != purpose) {
            throw ApiException.forbidden("File does not belong to you");
        }
        return f;
    }

    /**
     * CVs are visible only to their owner, the referrer the candidate sent them to, and admins (spec 13).
     * Profile pictures only where the app shows them (not every PHOTO: ids are sequential, and an anonymous
     * referrer's real photo must stay private).
     */
    public DownloadUrl downloadUrl(Long fileId, AuthPrincipal me) {
        StoredFile f = files.findById(fileId).orElseThrow(() -> ApiException.notFound("File"));
        boolean allowed = me.isAdmin()
                || f.getOwnerId().equals(me.id())
                || (f.getPurpose() == StoredFile.Purpose.PHOTO && requests.isVisiblePhoto(fileId, me.id()))
                // chat attachments and proofs: both parties of that request
                || requests.isSharedWithParty(fileId, me.id());
        if (!allowed) throw ApiException.forbidden("No access to this file");
        return new DownloadUrl(storage.presignedGetUrl(f.getStorageKey(), URL_TTL), Instant.now(clock).plus(URL_TTL));
    }

    /** Trust the bytes, not the client's Content-Type header. */
    private static String sniffMime(MultipartFile file) {
        try (InputStream in = file.getInputStream()) {
            byte[] h = in.readNBytes(12);
            if (h.length >= 4 && h[0] == '%' && h[1] == 'P' && h[2] == 'D' && h[3] == 'F') return "application/pdf";
            if (h.length >= 8 && (h[0] & 0xFF) == 0x89 && h[1] == 'P' && h[2] == 'N' && h[3] == 'G') return "image/png";
            if (h.length >= 3 && (h[0] & 0xFF) == 0xFF && (h[1] & 0xFF) == 0xD8 && (h[2] & 0xFF) == 0xFF) return "image/jpeg";
            if (h.length >= 12 && h[0] == 'R' && h[1] == 'I' && h[2] == 'F' && h[3] == 'F'
                    && h[8] == 'W' && h[9] == 'E' && h[10] == 'B' && h[11] == 'P') return "image/webp";
            return "application/octet-stream";
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
    }
}
