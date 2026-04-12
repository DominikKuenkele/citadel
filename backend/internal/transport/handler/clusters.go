package handler

import (
	"context"
	"fmt"

	"connectrpc.com/connect"
	pcv1 "github.com/dominikkuenkele/citadel/backend/gen/papercrawler/v1"
	pcconnect "github.com/dominikkuenkele/citadel/backend/gen/papercrawler/v1/papercrawlerv1connect"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// ClustersHandler implements ClustersServiceHandler.
type ClustersHandler struct {
	pcconnect.UnimplementedClustersServiceHandler
	Repository interface {
		GetClusters(ctx context.Context) ([]model.Cluster, error)
	}
	Commander interface {
		CreateOrUpdateCluster(ctx context.Context, cluster model.Cluster) error
		DeleteCluster(ctx context.Context, id string) error
	}
}

// GetClusters returns all topic clusters.
func (h *ClustersHandler) GetClusters(
	ctx context.Context,
	req *connect.Request[pcv1.GetClustersRequest],
) (*connect.Response[pcv1.GetClustersResponse], error) {
	clusters, err := h.Repository.GetClusters(ctx)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}
	result := make([]*pcv1.Cluster, len(clusters))
	for i, c := range clusters {
		result[i] = &pcv1.Cluster{
			Id:       c.ID,
			Name:     c.Name,
			Keywords: c.Keywords,
		}
	}
	return connect.NewResponse(&pcv1.GetClustersResponse{Clusters: result}), nil
}

// UpdateCluster creates or updates a single cluster.
func (h *ClustersHandler) UpdateCluster(
	ctx context.Context,
	req *connect.Request[pcv1.UpdateClusterRequest],
) (*connect.Response[pcv1.UpdateClusterResponse], error) {
	if req.Msg.Cluster == nil || req.Msg.Cluster.Id == "" {
		return nil, connect.NewError(connect.CodeInvalidArgument, fmt.Errorf("cluster id required"))
	}

	cluster := model.Cluster{
		ID:       req.Msg.Cluster.Id,
		Name:     req.Msg.Cluster.Name,
		Keywords: req.Msg.Cluster.Keywords,
	}

	if err := h.Commander.CreateOrUpdateCluster(ctx, cluster); err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}

	return connect.NewResponse(&pcv1.UpdateClusterResponse{}), nil
}

// DeleteCluster removes a cluster by ID.
func (h *ClustersHandler) DeleteCluster(
	ctx context.Context,
	req *connect.Request[pcv1.DeleteClusterRequest],
) (*connect.Response[pcv1.DeleteClusterResponse], error) {
	if req.Msg.Id == "" {
		return nil, connect.NewError(connect.CodeInvalidArgument, fmt.Errorf("cluster id required"))
	}

	if err := h.Commander.DeleteCluster(ctx, req.Msg.Id); err != nil {
		return nil, connect.NewError(connect.CodeNotFound, err)
	}

	return connect.NewResponse(&pcv1.DeleteClusterResponse{}), nil
}
