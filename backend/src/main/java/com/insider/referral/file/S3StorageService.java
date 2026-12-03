package com.insider.referral.file;

import java.io.InputStream;
import java.net.URI;
import java.time.Duration;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import software.amazon.awssdk.auth.credentials.AwsBasicCredentials;
import software.amazon.awssdk.auth.credentials.StaticCredentialsProvider;
import software.amazon.awssdk.core.sync.RequestBody;
import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.S3Configuration;
import software.amazon.awssdk.services.s3.model.DeleteObjectRequest;
import software.amazon.awssdk.services.s3.model.GetObjectRequest;
import software.amazon.awssdk.services.s3.model.PutObjectRequest;
import software.amazon.awssdk.services.s3.presigner.S3Presigner;
import software.amazon.awssdk.services.s3.presigner.model.GetObjectPresignRequest;

@Service
public class S3StorageService implements StorageService {
    private final S3Client client;
    private final S3Presigner presigner;
    private final String bucket;

    public S3StorageService(@Value("${app.s3.endpoint}") String endpoint,
                            @Value("${app.s3.public-endpoint:${app.s3.endpoint}}") String publicEndpoint,
                            @Value("${app.s3.access-key}") String accessKey,
                            @Value("${app.s3.secret-key}") String secretKey,
                            @Value("${app.s3.region:us-east-1}") String region,
                            @Value("${app.s3.bucket}") String bucket) {
        var creds = StaticCredentialsProvider.create(AwsBasicCredentials.create(accessKey, secretKey));
        var pathStyle = S3Configuration.builder().pathStyleAccessEnabled(true).build();
        this.client = S3Client.builder().endpointOverride(URI.create(endpoint)).region(Region.of(region))
                .credentialsProvider(creds).serviceConfiguration(pathStyle).build();
        // Signed URLs must point at the host the browser/phone can reach.
        this.presigner = S3Presigner.builder().endpointOverride(URI.create(publicEndpoint)).region(Region.of(region))
                .credentialsProvider(creds).serviceConfiguration(pathStyle).build();
        this.bucket = bucket;
    }

    @Override
    public void put(String key, InputStream data, long size, String contentType) {
        client.putObject(PutObjectRequest.builder().bucket(bucket).key(key).contentType(contentType).build(),
                RequestBody.fromInputStream(data, size));
    }

    @Override
    public String presignedGetUrl(String key, Duration ttl) {
        var get = GetObjectRequest.builder().bucket(bucket).key(key).build();
        return presigner.presignGetObject(GetObjectPresignRequest.builder().signatureDuration(ttl).getObjectRequest(get).build())
                .url().toString();
    }

    @Override
    public void delete(String key) {
        client.deleteObject(DeleteObjectRequest.builder().bucket(bucket).key(key).build());
    }
}
