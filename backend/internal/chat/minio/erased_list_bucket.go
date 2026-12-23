package minio

import (
	"bytes"
	"context"
	"fmt"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/config"
	"github.com/minio/minio-go/v7"
	"github.com/minio/minio-go/v7/pkg/credentials"
)

// ErasedListFolder is where the erasure worker writes the erased and pending
// list in the backup bucket. backup.sh deletes its files after 35 days.
const ErasedListFolder = "erased-hourly/"

// ErasedListBucket writes the erasure worker's list to the off-server backup
// bucket (F-001 T148). It lives here because ADR-023 keeps every MinIO SDK
// import in this package; it is not chat media.
type ErasedListBucket struct {
	client objectClient
	bucket string
}

// NewErasedListBucket builds the writer. It never dials storage.
func NewErasedListBucket(cfg config.ErasedListExportConfig) (*ErasedListBucket, error) {
	client, err := minio.New(cfg.Endpoint, &minio.Options{
		Creds:  credentials.NewStaticV4(cfg.AccessKeyID, cfg.SecretAccessKey, ""),
		Secure: cfg.UseSSL,
	})
	if err != nil {
		return nil, fmt.Errorf("init erased-list object-store client: %w", err)
	}
	return &ErasedListBucket{client: client, bucket: cfg.Bucket}, nil
}

// PutErasedList stores one list under ErasedListFolder.
func (b *ErasedListBucket) PutErasedList(ctx context.Context, name string, body []byte) error {
	_, err := b.client.PutObject(ctx, b.bucket, ErasedListFolder+name, bytes.NewReader(body), int64(len(body)),
		minio.PutObjectOptions{ContentType: "text/csv"})
	if err != nil {
		return fmt.Errorf("put erased list: %w", err)
	}
	return nil
}
